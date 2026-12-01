import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../app/app_state.dart';
import '../models/tank.dart';
import '../services/tank_inventory_service.dart';
import '../services/water_circle_detector.dart';
import '../utils/number_formatting.dart';

/// Pantalla de medición y calibración proyectiva (1/r) por foto guiada
/// aplicable a cualquiera de los dos tanques (Agua Cruda o Agua Filtrada).
///
/// - Bloquea el zoom en `1.0x` y enciende la linterna (`FlashMode.torch`).
/// - Muestra un nivel de burbuja en tiempo real (±2°) con acelerómetro.
/// - Pre-posiciona automáticamente el aro con [WaterCircleDetector] y permite
///   ajuste fino por pellizco, arrastre y slider.
/// - Elimina siempre el archivo temporal de la foto al confirmar, repetir o salir.
class TankPhotoMeasureScreen extends StatefulWidget {
  const TankPhotoMeasureScreen({
    super.key,
    required this.appState,
    required this.tankId,
    this.returnPercentOnly = false,
  });

  final AppState appState;
  final TankId tankId;

  /// Si es `true`, al confirmar devuelve el porcentaje detectado (`double`)
  /// al modal llamador (ej. Llenar Cruda o Filtrar 1→2) en lugar de registrar
  /// directamente un movimiento `PHOTO_AUDIT`.
  final bool returnPercentOnly;

  @override
  State<TankPhotoMeasureScreen> createState() => _TankPhotoMeasureScreenState();
}

class _TankPhotoMeasureScreenState extends State<TankPhotoMeasureScreen>
    with WidgetsBindingObserver {
  CameraController? _cameraController;
  bool _isCameraInitializing = true;
  String? _cameraError;
  bool _torchOn = true;
  bool _isCapturing = false;

  // Sensor acelerómetro (nivel de burbuja ±2°).
  StreamSubscription<AccelerometerEvent>? _accelSub;
  bool _hasSensorReading = false;
  bool _sensorFallbackAllowed = false;
  Timer? _sensorTimeoutTimer;
  double _filteredAx = 0.0;
  double _filteredAy = 0.0;
  double _filteredAz = 9.81;
  double _totalTiltDeg = 90.0;

  // Estado post-captura.
  File? _tempPhotoFile;
  Uint8List? _capturedBytes;
  double _imageAspectRatio = 3 / 4;
  bool _isDetectingCircle = false;
  double _autoConfidence = 0.0;

  // Geometría del aro ajustable (coordenadas normalizadas).
  double _centerX = 0.5;
  double _centerY = 0.45;
  double _radiusNorm = 0.28;
  double _gestureStartRadius = 0.28;

  static const double _levelToleranceDeg = 2.0;

  TankEntity get _tank => widget.appState.tankById(widget.tankId);

  bool get _isLevel =>
      (_hasSensorReading && _totalTiltDeg <= _levelToleranceDeg) ||
      _sensorFallbackAllowed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initCamera();
    _startAccelerometer();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _accelSub?.cancel();
    _sensorTimeoutTimer?.cancel();
    _disposeCamera();
    _deleteTempPhotoSync();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _disposeCamera();
    } else if (state == AppLifecycleState.resumed && _capturedBytes == null) {
      _initCamera();
    }
  }

  Future<void> _disposeCamera() async {
    final controller = _cameraController;
    _cameraController = null;
    if (controller == null) return;
    try {
      if (controller.value.isInitialized) {
        await controller.setFlashMode(FlashMode.off);
      }
    } catch (_) {}
    await controller.dispose();
  }

  Future<void> _initCamera() async {
    setState(() {
      _isCameraInitializing = true;
      _cameraError = null;
    });

    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        if (!mounted) return;
        setState(() {
          _isCameraInitializing = false;
          _cameraError = 'No se encontró ninguna cámara disponible.';
        });
        return;
      }

      final rear = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );

      final controller = CameraController(
        rear,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );

      await controller.initialize();

      // Bloquear zoom en 1.0x para mantener consistencia proyectiva.
      try {
        final minZoom = await controller.getMinZoomLevel();
        final maxZoom = await controller.getMaxZoomLevel();
        final targetZoom = 1.0.clamp(minZoom, maxZoom).toDouble();
        await controller.setZoomLevel(targetZoom);
      } catch (_) {}

      // Encender linterna automáticamente para iluminar el espejo de agua.
      var torchEnabled = false;
      try {
        await controller.setFlashMode(FlashMode.torch);
        torchEnabled = true;
      } catch (_) {
        torchEnabled = false;
      }

      if (!mounted) {
        await controller.dispose();
        return;
      }

      setState(() {
        _cameraController = controller;
        _torchOn = torchEnabled;
        _isCameraInitializing = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isCameraInitializing = false;
        _cameraError =
            'No se pudo iniciar la cámara. Verifica los permisos de cámara.\n($e)';
      });
    }
  }

  void _startAccelerometer() {
    _sensorTimeoutTimer?.cancel();
    _sensorTimeoutTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && !_hasSensorReading) {
        setState(() => _sensorFallbackAllowed = true);
      }
    });

    _accelSub?.cancel();
    _accelSub = accelerometerEventStream().listen(
      (event) {
        // Filtro pasa-bajos para suavizar el movimiento de la burbuja.
        const alpha = 0.25;
        if (!_hasSensorReading) {
          _filteredAx = event.x;
          _filteredAy = event.y;
          _filteredAz = event.z;
        } else {
          _filteredAx += alpha * (event.x - _filteredAx);
          _filteredAy += alpha * (event.y - _filteredAy);
          _filteredAz += alpha * (event.z - _filteredAz);
        }

        final horizMag = math.sqrt(
          _filteredAx * _filteredAx + _filteredAy * _filteredAy,
        );
        final tiltRad = math.atan2(horizMag, _filteredAz.abs());
        final tiltDeg = tiltRad * (180.0 / math.pi);

        if (!mounted) return;
        setState(() {
          _hasSensorReading = true;
          _totalTiltDeg = tiltDeg;
        });
      },
      onError: (_) {
        if (mounted) {
          setState(() => _sensorFallbackAllowed = true);
        }
      },
    );
  }

  Future<void> _toggleTorch() async {
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return;
    final next = !_torchOn;
    try {
      await controller.setFlashMode(next ? FlashMode.torch : FlashMode.off);
      if (mounted) setState(() => _torchOn = next);
    } catch (_) {}
  }

  Future<void> _capturePhoto() async {
    final controller = _cameraController;
    if (controller == null ||
        !controller.value.isInitialized ||
        _isCapturing) {
      return;
    }

    setState(() => _isCapturing = true);
    try {
      final xFile = await controller.takePicture();
      final file = File(xFile.path);
      final bytes = await file.readAsBytes();

      // Apagar linterna tras capturar para ahorrar batería y no encandilar.
      try {
        await controller.setFlashMode(FlashMode.off);
      } catch (_) {}

      // Obtener dimensiones reales de la imagen para mapear 1:1 el aro.
      final aspect = await _readImageAspectRatio(bytes);

      await _deleteTempPhotoAsync();
      _tempPhotoFile = file;

      if (!mounted) {
        await _deleteTempPhotoAsync();
        return;
      }

      setState(() {
        _capturedBytes = bytes;
        _imageAspectRatio = aspect;
        _isCapturing = false;
        _isDetectingCircle = true;
      });

      // Ejecutar detección automática del círculo en un isolate secundario.
      final detected = await compute(WaterCircleDetector.detect, bytes);
      if (!mounted) return;
      setState(() {
        _centerX = detected.centerX.clamp(0.15, 0.85);
        _centerY = detected.centerY.clamp(0.15, 0.85);
        _radiusNorm = detected.radiusNormalized.clamp(0.08, 0.49);
        _autoConfidence = detected.confidence;
        _isDetectingCircle = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isCapturing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo capturar la foto: $e')),
      );
    }
  }

  Future<double> _readImageAspectRatio(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final image = frame.image;
      final ratio = image.width / image.height;
      image.dispose();
      codec.dispose();
      return ratio;
    } catch (_) {
      return 3 / 4;
    }
  }

  Future<void> _deleteTempPhotoAsync() async {
    final file = _tempPhotoFile;
    _tempPhotoFile = null;
    if (file == null) return;
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  void _deleteTempPhotoSync() {
    final file = _tempPhotoFile;
    _tempPhotoFile = null;
    if (file == null) return;
    try {
      if (file.existsSync()) {
        file.deleteSync();
      }
    } catch (_) {}
  }

  Future<void> _retakePhoto() async {
    await _deleteTempPhotoAsync();
    if (!mounted) return;
    setState(() {
      _capturedBytes = null;
      _isDetectingCircle = false;
      _autoConfidence = 0.0;
    });
    final controller = _cameraController;
    if (controller != null && controller.value.isInitialized) {
      try {
        await controller.setFlashMode(FlashMode.torch);
        if (mounted) setState(() => _torchOn = true);
      } catch (_) {}
    } else {
      await _initCamera();
    }
  }

  Future<void> _saveCalibrationPoint({required bool isFullPoint}) async {
    final tank = _tank;
    if (isFullPoint &&
        tank.calibRMin != null &&
        _radiusNorm <= tank.calibRMin!) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'El aro de 100% (lleno) debe ser más grande que el de 0% (mínimo). Ajusta el círculo.',
          ),
        ),
      );
      return;
    }
    if (!isFullPoint &&
        tank.calibRMax != null &&
        _radiusNorm >= tank.calibRMax!) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'El aro de 0% (mínimo) debe ser más pequeño que el de 100% (lleno). Ajusta el círculo.',
          ),
        ),
      );
      return;
    }

    await widget.appState.saveTankPhotoCalibration(
      tankId: widget.tankId,
      isFullPoint: isFullPoint,
      radiusNormalized: _radiusNorm,
    );

    if (!mounted) return;
    final updatedTank = _tank;
    if (updatedTank.isPhotoCalibrated) {
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            '¡Calibración completa para ambos tanques! Ya no tendrás que volver a calibrarlos.',
          ),
        ),
      );
    } else {
      await _deleteTempPhotoAsync();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isFullPoint
                ? 'Punto 100% guardado para ambos tanques. Cuando alguno esté en mínimo (0%), toma una foto para completar la calibración única.'
                : 'Punto 0% guardado para ambos tanques. Cuando alguno esté lleno (100%), toma una foto para completar la calibración única.',
          ),
        ),
      );
      Navigator.of(context).pop<double?>(null);
    }
  }

  Future<void> _confirmMeasurement(double detectedPercent) async {
    if (!widget.returnPercentOnly) {
      await widget.appState.applyPhotoMeasurement(
        tankId: widget.tankId,
        detectedPercent: detectedPercent,
        radiusNormalized: _radiusNorm,
      );
    }
    await _deleteTempPhotoAsync();
    if (!mounted) return;
    Navigator.of(context).pop<double?>(detectedPercent);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: _capturedBytes == null
            ? _buildCameraStage(context)
            : _buildReviewStage(context),
      ),
    );
  }

  static const _aqua = Color(0xFF22D3EE);
  static const _success = Color(0xFF4ADE80);
  static const _warning = Color(0xFFFB923C);
  static const _danger = Color(0xFFF87171);
  static const _panelBg = Color(0xFF131E30);
  static const _panelCard = Color(0xFF1B273A);

  Widget _buildCameraStage(BuildContext context) {
    final tank = _tank;
    final controller = _cameraController;
    final isLevel = _isLevel;
    final levelColor = isLevel ? _success : _warning;

    // Desplazamiento de la burbuja en el reticle (-1..1).
    final normX = (-_filteredAx / 3.5).clamp(-1.0, 1.0);
    final normY = (_filteredAy / 3.5).clamp(-1.0, 1.0);

    return Stack(
      fit: StackFit.expand,
      children: [
        if (_isCameraInitializing)
          const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(color: _aqua),
                SizedBox(height: 12),
                Text(
                  'Iniciando cámara y linterna...',
                  style: TextStyle(color: Colors.white),
                ),
              ],
            ),
          )
        else if (_cameraError != null)
          Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.videocam_off_rounded,
                    color: _danger,
                    size: 48,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _cameraError!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: _initCamera,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Reintentar'),
                  ),
                ],
              ),
            ),
          )
        else if (controller != null && controller.value.isInitialized)
          Center(child: CameraPreview(controller)),

        // Barra superior con información del tanque, calibración y linterna.
        Positioned(
          top: 8,
          left: 12,
          right: 12,
          child: Row(
            children: [
              _CircleIconBtn(
                icon: Icons.close_rounded,
                tooltip: 'Cancelar',
                onTap: () async {
                  await _deleteTempPhotoAsync();
                  if (context.mounted) Navigator.of(context).pop<double?>(null);
                },
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.62),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.16),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${tank.id.title} · ${tank.id.subtitle}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        tank.isPhotoCalibrated
                            ? 'Zoom 1.0x · Calibrado (0% y 100%)'
                            : _calibrationHint(tank),
                        style: TextStyle(
                          color: tank.isPhotoCalibrated
                              ? _aqua
                              : _warning,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              _CircleIconBtn(
                icon: _torchOn
                    ? Icons.flashlight_on_rounded
                    : Icons.flashlight_off_rounded,
                tooltip: _torchOn ? 'Apagar linterna' : 'Encender linterna',
                activeColor: _torchOn ? _warning : null,
                onTap: _toggleTorch,
              ),
            ],
          ),
        ),

        // Nivel de burbuja central en tiempo real (±2°).
        if (!_isCameraInitializing && _cameraError == null)
          IgnorePointer(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 120,
                    height: 120,
                    child: CustomPaint(
                      painter: _BubbleLevelPainter(
                        normX: normX,
                        normY: normY,
                        isLevel: isLevel,
                        color: levelColor,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.68),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: levelColor.withValues(alpha: 0.7),
                      ),
                    ),
                    child: Text(
                      _hasSensorReading
                          ? (isLevel
                              ? '${_totalTiltDeg.toStringAsFixed(1)}° · Nivelado (±2°)'
                              : '${_totalTiltDeg.toStringAsFixed(1)}° · Pon el teléfono horizontal')
                          : 'Acelerómetro no detectado · Apoya horizontal',
                      style: TextStyle(
                        color: levelColor,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

        // Marca visual de apoyo en el borde inferior + botón disparador.
        Positioned(
          left: 16,
          right: 16,
          bottom: 14,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Botón de disparo.
              GestureDetector(
                onTap: (isLevel && !_isCapturing && _cameraError == null)
                    ? _capturePhoto
                    : null,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: 74,
                  height: 74,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isLevel
                        ? Colors.white
                        : Colors.white.withValues(alpha: 0.28),
                    border: Border.all(
                      color: isLevel ? _success : Colors.white54,
                      width: 4,
                    ),
                  ),
                  child: _isCapturing
                      ? const Padding(
                          padding: EdgeInsets.all(20),
                          child: CircularProgressIndicator(strokeWidth: 3),
                        )
                      : Icon(
                          Icons.camera_alt_rounded,
                          size: 32,
                          color: isLevel ? Colors.black : Colors.white60,
                        ),
                ),
              ),
              const SizedBox(height: 14),
              // Guía visual de apoyo en el borde superior del tanque.
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.68),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: _aqua.withValues(alpha: 0.65),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 24,
                      height: 3,
                      decoration: BoxDecoration(
                        color: _aqua,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Flexible(
                      child: Text(
                        'Apoya este borde en la boca superior del tanque',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      width: 24,
                      height: 3,
                      decoration: BoxDecoration(
                        color: _aqua,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildReviewStage(BuildContext context) {
    final tank = _tank;
    final detectedPercent = TankInventoryService.calculateFillPercentFromRadius(
      radius: _radiusNorm,
      rMin: tank.calibRMin,
      rMax: tank.calibRMax,
    );
    final detectedLiters = detectedPercent != null
        ? (tank.usableCapacityLiters * detectedPercent) / 100.0
        : null;
    final diffLiters = detectedLiters != null
        ? detectedLiters - tank.currentLiters
        : null;

    return Column(
      children: [
        // Encabezado superior.
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          child: Row(
            children: [
              _CircleIconBtn(
                icon: Icons.close_rounded,
                tooltip: 'Cancelar',
                onTap: () async {
                  await _deleteTempPhotoAsync();
                  if (context.mounted) Navigator.of(context).pop<double?>(null);
                },
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Alinea el aro · ${tank.id.title}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    Text(
                      _isDetectingCircle
                          ? 'Detectando contorno del agua...'
                          : (_autoConfidence > 0.35
                              ? 'Aro pre-ajustado automáticamente · Puedes afinarlo'
                              : 'Arrastra el centro y pellizca o usa el slider'),
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: _retakePhoto,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Repetir'),
                style: TextButton.styleFrom(foregroundColor: _aqua),
              ),
            ],
          ),
        ),

        // Visor de imagen con aro interactivo 1:1.
        Expanded(
          child: Center(
            child: AspectRatio(
              aspectRatio: _imageAspectRatio,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final w = constraints.maxWidth;
                  final h = constraints.maxHeight;
                  final minDim = math.min(w, h);
                  return GestureDetector(
                    onScaleStart: (_) {
                      _gestureStartRadius = _radiusNorm;
                    },
                    onScaleUpdate: (details) {
                      setState(() {
                        if (details.pointerCount >= 2) {
                          _radiusNorm = (_gestureStartRadius * details.scale)
                              .clamp(0.08, 0.49);
                        }
                        _centerX =
                            (_centerX + details.focalPointDelta.dx / w).clamp(
                          0.12,
                          0.88,
                        );
                        _centerY =
                            (_centerY + details.focalPointDelta.dy / h).clamp(
                          0.12,
                          0.88,
                        );
                      });
                    },
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Image.memory(
                          _capturedBytes!,
                          fit: BoxFit.fill,
                          gaplessPlayback: true,
                        ),
                        CustomPaint(
                          painter: _WaterRingOverlayPainter(
                            center: Offset(_centerX * w, _centerY * h),
                            radius: _radiusNorm * minDim,
                          ),
                        ),
                        if (_isDetectingCircle)
                          Container(
                            color: Colors.black38,
                            child: const Center(
                              child: CircularProgressIndicator(
                                color: _aqua,
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),

        // Panel inferior de ajuste fino, calibración y confirmación.
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          decoration: BoxDecoration(
            color: _panelBg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            border: Border(
              top: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Slider de radio fino.
              Row(
                children: [
                  const Icon(
                    Icons.adjust_rounded,
                    size: 18,
                    color: _aqua,
                  ),
                  const SizedBox(width: 6),
                  const Text(
                    'Radio',
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Expanded(
                    child: Slider(
                      value: _radiusNorm.clamp(0.08, 0.49),
                      min: 0.08,
                      max: 0.49,
                      activeColor: _aqua,
                      onChanged: (v) => setState(() => _radiusNorm = v),
                    ),
                  ),
                  Text(
                    'r=${_radiusNorm.toStringAsFixed(3)}',
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 12,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),

              // Resultado proyectivo si ya existen ambos puntos de calibración.
              if (detectedPercent != null && detectedLiters != null) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: _panelCard,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _aqua.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Detectado: ${detectedPercent.round()}% (${NumberFormatting.formatInput(detectedLiters, maxDecimals: 0)} L)',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Sistema: ${tank.fillPercentRounded}% (${NumberFormatting.formatInput(tank.currentLiters, maxDecimals: 0)} L) · Diferencia: ${diffLiters! >= 0 ? '+' : ''}${NumberFormatting.formatInput(diffLiters, maxDecimals: 0)} L',
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 46,
                  child: FilledButton.icon(
                    onPressed: () => _confirmMeasurement(detectedPercent),
                    icon: const Icon(Icons.check_circle_rounded),
                    label: Text(
                      widget.returnPercentOnly
                          ? 'Usar este nivel (${detectedPercent.round()}%)'
                          : 'Actualizar ${tank.id.title} a ${detectedPercent.round()}%',
                    ),
                  ),
                ),
              ] else ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: _warning.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: _warning.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    _calibrationHint(tank),
                    style: const TextStyle(
                      color: _warning,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                // Solo se muestran los puntos faltantes; al completar ambos,
                // estos botones desaparecen (se reinician solo desde Configuración).
                Row(
                  children: [
                    if (tank.calibRMin == null)
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed: () =>
                              _saveCalibrationPoint(isFullPoint: false),
                          icon: const Icon(Icons.water_drop_outlined, size: 18),
                          label: const Text('Guardar mínimo (0%)'),
                        ),
                      ),
                    if (tank.calibRMin == null && tank.calibRMax == null)
                      const SizedBox(width: 8),
                    if (tank.calibRMax == null)
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () =>
                              _saveCalibrationPoint(isFullPoint: true),
                          icon: const Icon(Icons.water_rounded, size: 18),
                          label: const Text('Guardar lleno (100%)'),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  String _calibrationHint(TankEntity tank) {
    if (tank.calibRMin == null && tank.calibRMax == null) {
      return 'Calibración única (paso 1 de 2): alinea el aro con el borde del agua y guarda si el tanque está en su mínimo (0%) o lleno (100%).';
    }
    if (tank.calibRMin == null) {
      return 'Calibración única (paso 2 de 2): ya tienes el 100% guardado. Cuando el tanque esté en mínimo (corte de succión), pulsa "Guardar mínimo (0%)".';
    }
    return 'Calibración única (paso 2 de 2): ya tienes el 0% guardado. Cuando el tanque esté lleno, pulsa "Guardar lleno (100%)".';
  }
}

class _CircleIconBtn extends StatelessWidget {
  const _CircleIconBtn({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.activeColor,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final Color? activeColor;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.black.withValues(alpha: 0.6),
            border: Border.all(
              color: (activeColor ?? Colors.white).withValues(alpha: 0.3),
            ),
          ),
          child: Icon(icon, color: activeColor ?? Colors.white, size: 22),
        ),
      ),
    );
  }
}

class _BubbleLevelPainter extends CustomPainter {
  const _BubbleLevelPainter({
    required this.normX,
    required this.normY,
    required this.isLevel,
    required this.color,
  });

  final double normX;
  final double normY;
  final bool isLevel;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerR = size.width / 2 - 4;
    final innerTargetR = 16.0;

    final outerPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    canvas.drawCircle(center, outerR, outerPaint);

    // Cruz guía.
    final crossPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.28)
      ..strokeWidth = 1.0;
    canvas.drawLine(
      Offset(center.dx - outerR, center.dy),
      Offset(center.dx + outerR, center.dy),
      crossPaint,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy - outerR),
      Offset(center.dx, center.dy + outerR),
      crossPaint,
    );

    // Anillo objetivo (±2°).
    final targetPaint = Paint()
      ..color = color.withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = isLevel ? 2.6 : 1.6;
    canvas.drawCircle(center, innerTargetR, targetPaint);

    // Burbuja móvil.
    final maxTravel = outerR - 12;
    final bubbleOffset = Offset(
      center.dx + normX * maxTravel,
      center.dy + normY * maxTravel,
    );
    final bubbleFill = Paint()
      ..color = color.withValues(alpha: 0.85)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(bubbleOffset, 10, bubbleFill);
    canvas.drawCircle(
      bubbleOffset,
      10,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(covariant _BubbleLevelPainter oldDelegate) {
    return oldDelegate.normX != normX ||
        oldDelegate.normY != normY ||
        oldDelegate.isLevel != isLevel ||
        oldDelegate.color != color;
  }
}

class _WaterRingOverlayPainter extends CustomPainter {
  const _WaterRingOverlayPainter({
    required this.center,
    required this.radius,
  });

  final Offset center;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    // Sombra exterior suave para destacar el contorno del agua.
    final outerPath = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height))
      ..addOval(Rect.fromCircle(center: center, radius: radius))
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(
      outerPath,
      Paint()..color = Colors.black.withValues(alpha: 0.35),
    );

    // Aro principal de medición.
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = _TankPhotoMeasureScreenState._aqua
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6,
    );

    // Mira central para arrastrar el centro fácilmente.
    final crossPaint = Paint()
      ..color = _TankPhotoMeasureScreenState._aqua.withValues(alpha: 0.9)
      ..strokeWidth = 1.6;
    canvas.drawLine(
      Offset(center.dx - 10, center.dy),
      Offset(center.dx + 10, center.dy),
      crossPaint,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy - 10),
      Offset(center.dx, center.dy + 10),
      crossPaint,
    );
    canvas.drawCircle(
      center,
      3.5,
      Paint()..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(covariant _WaterRingOverlayPainter oldDelegate) {
    return oldDelegate.center != center || oldDelegate.radius != radius;
  }
}
