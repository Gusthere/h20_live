import 'package:material_ui/material_ui.dart';

import '../app/app_theme.dart';
import '../services/app_update_service.dart';

/// Muestra el diálogo de actualización disponible con progreso de descarga en vivo.
Future<void> showAppUpdateDialog(
  BuildContext context, {
  required AppUpdateInfo info,
  required bool mandatory,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: !mandatory,
    builder: (_) => _AppUpdateDialog(info: info, mandatory: mandatory),
  );
}

class _AppUpdateDialog extends StatefulWidget {
  const _AppUpdateDialog({required this.info, required this.mandatory});

  final AppUpdateInfo info;
  final bool mandatory;

  @override
  State<_AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<_AppUpdateDialog> {
  bool _isDownloading = false;
  double _progress = 0.0;
  String? _statusMessage;

  Future<void> _startDownload() async {
    if (_isDownloading) return;
    setState(() {
      _isDownloading = true;
      _progress = 0.0;
      _statusMessage = 'Descargando actualización...';
    });

    final result = await AppUpdateService.downloadAndInstall(
      widget.info,
      onProgress: (p) {
        if (mounted) setState(() => _progress = p);
      },
    );

    if (!mounted) return;
    switch (result) {
      case ApkInstallResult.launched:
        setState(() {
          _isDownloading = false;
          _statusMessage =
              'Instalador abierto. Confirma "Actualizar" para conservar tus datos.';
        });
      case ApkInstallResult.needsPermission:
        setState(() {
          _isDownloading = false;
          _statusMessage =
              'Activa "Permitir desde esta fuente" para H2O Live y vuelve a pulsar Actualizar.';
        });
      case ApkInstallResult.failed:
        setState(() {
          _isDownloading = false;
          _statusMessage =
              'No se pudo descargar el APK. Verifica tu conexión e intenta de nuevo.';
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = H2oColors.of(context);
    return PopScope(
      canPop: !widget.mandatory && !_isDownloading,
      child: AlertDialog(
        title: Row(
          children: [
            Icon(Icons.system_update_rounded, color: tokens.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Nueva versión ${widget.info.latestVersion}',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.info.notes.isNotEmpty)
              Text(
                widget.info.notes,
                style: TextStyle(fontSize: 13.5, color: tokens.ink),
              ),
            const SizedBox(height: 10),
            Text(
              'Tus ventas, clientes, fiados y tanques se conservan intactos al actualizar.',
              style: TextStyle(fontSize: 12, color: tokens.muted),
            ),
            if (_isDownloading) ...[
              const SizedBox(height: 14),
              LinearProgressIndicator(value: _progress > 0 ? _progress : null),
              const SizedBox(height: 6),
              Text(
                _progress > 0
                    ? 'Descargando ${(100 * _progress).round()}%...'
                    : 'Conectando con GitHub Releases...',
                style: TextStyle(fontSize: 12, color: tokens.muted),
              ),
            ] else if (_statusMessage != null) ...[
              const SizedBox(height: 12),
              Text(
                _statusMessage!,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: tokens.primary,
                ),
              ),
            ],
          ],
        ),
        actions: [
          if (!widget.mandatory && !_isDownloading)
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Más tarde'),
            ),
          FilledButton.icon(
            onPressed: _isDownloading ? null : _startDownload,
            icon: const Icon(Icons.download_rounded, size: 18),
            label: Text(_isDownloading ? 'Descargando...' : 'Actualizar ahora'),
          ),
        ],
      ),
    );
  }
}
