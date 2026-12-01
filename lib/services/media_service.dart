import 'dart:io';
import 'dart:math' as math;

import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

/// Resultado del procesamiento y recorte automático de un código QR de Pago Móvil.
class QrCropResult {
  const QrCropResult.success(this.croppedPath) : errorMessage = null;
  const QrCropResult.failure(this.errorMessage) : croppedPath = null;

  final String? croppedPath;
  final String? errorMessage;

  bool get isSuccess => croppedPath != null;
}

/// Contrato de gestión multimedia local (cámara de custodia, garbage collection y QR auto-crop).
abstract class MediaService {
  /// Toma una fotografía comprimida de un envase en custodia y devuelve la ruta local.
  Future<String?> captureCustodyBottlePhoto();

  /// Elimina del almacenamiento local la foto asociada a un botellón ya entregado.
  Future<void> deleteCustodyPhoto(String? photoPath);

  /// Selecciona una imagen/captura bancaria, verifica que contenga un QR válido
  /// usando ML Kit en el dispositivo y lo recorta automáticamente con margen de seguridad.
  Future<QrCropResult> pickAndAutoCropQr();

  /// Elimina la imagen QR guardada de Pago Móvil.
  Future<void> deleteSavedQr(String? qrPath);
}

class DeviceMediaService implements MediaService {
  DeviceMediaService({ImagePicker? picker}) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;
  final Uuid _uuid = const Uuid();

  @override
  Future<String?> captureCustodyBottlePhoto() async {
    final picked = await _picker.pickImage(
      source: ImageSource.camera,
      maxWidth: 1024,
      maxHeight: 1024,
      imageQuality: 72,
    );
    if (picked == null) return null;

    final docDir = await getApplicationDocumentsDirectory();
    final custodyDir = Directory(p.join(docDir.path, 'custody_photos'));
    if (!await custodyDir.exists()) {
      await custodyDir.create(recursive: true);
    }

    final targetPath = p.join(custodyDir.path, '${_uuid.v4()}.jpg');
    final bytes = await picked.readAsBytes();

    // Compresión ligera adicional si el dispositivo no aplicó compresión agresiva.
    final decoded = img.decodeImage(bytes);
    if (decoded != null) {
      final oriented = img.bakeOrientation(decoded);
      final resized = oriented.width > 960
          ? img.copyResize(oriented, width: 960)
          : oriented;
      final compressed = img.encodeJpg(resized, quality: 72);
      await File(targetPath).writeAsBytes(compressed, flush: true);
    } else {
      await File(targetPath).writeAsBytes(bytes, flush: true);
    }

    return targetPath;
  }

  @override
  Future<void> deleteCustodyPhoto(String? photoPath) async {
    if (photoPath == null || photoPath.trim().isEmpty) return;
    try {
      final file = File(photoPath);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Si el archivo ya fue borrado o no existe, continuamos sin bloquear la entrega.
    }
  }

  @override
  Future<QrCropResult> pickAndAutoCropQr() async {
    final picked = await _picker.pickImage(source: ImageSource.gallery);
    if (picked == null) {
      return const QrCropResult.failure('No se seleccionó ninguna imagen.');
    }

    final scanner = BarcodeScanner(formats: [BarcodeFormat.qrCode]);
    try {
      final inputImage = InputImage.fromFilePath(picked.path);
      final barcodes = await scanner.processImage(inputImage);

      final qrBarcode = barcodes.where((b) {
        final rect = b.boundingBox;
        return rect.width > 10 && rect.height > 10;
      }).firstOrNull;

      if (qrBarcode == null) {
        return const QrCropResult.failure(
          'No se detectó ningún código QR válido en la imagen seleccionada. '
          'Intenta con una captura más nítida.',
        );
      }

      final bytes = await picked.readAsBytes();
      final decoded = img.decodeImage(bytes);
      if (decoded == null) {
        return const QrCropResult.failure(
          'No se pudo leer el formato de la imagen seleccionada.',
        );
      }

      final oriented = img.bakeOrientation(decoded);
      final box = qrBarcode.boundingBox;

      // Margen de seguridad (quiet zone) del 12% alrededor del código QR.
      final marginX = (box.width * 0.12).round();
      final marginY = (box.height * 0.12).round();

      final left = math.max(0, box.left.round() - marginX);
      final top = math.max(0, box.top.round() - marginY);
      final right = math.min(oriented.width, box.right.round() + marginX);
      final bottom = math.min(oriented.height, box.bottom.round() + marginY);

      final cropWidth = math.max(1, right - left);
      final cropHeight = math.max(1, bottom - top);

      final cropped = img.copyCrop(
        oriented,
        x: left,
        y: top,
        width: cropWidth,
        height: cropHeight,
      );

      final docDir = await getApplicationDocumentsDirectory();
      final qrDir = Directory(p.join(docDir.path, 'pago_movil'));
      if (!await qrDir.exists()) {
        await qrDir.create(recursive: true);
      }

      final savedPath = p.join(
        qrDir.path,
        'qr_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await File(savedPath).writeAsBytes(img.encodePng(cropped), flush: true);

      return QrCropResult.success(savedPath);
    } catch (_) {
      return const QrCropResult.failure(
        'No se pudo procesar el código QR en el dispositivo. '
        'Intenta con otra captura de pantalla más nítida.',
      );
    } finally {
      await scanner.close();
    }
  }

  @override
  Future<void> deleteSavedQr(String? qrPath) async {
    await deleteCustodyPhoto(qrPath);
  }
}
