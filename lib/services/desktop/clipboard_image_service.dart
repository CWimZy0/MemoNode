import 'dart:io';
import 'package:uuid/uuid.dart';
import '../../models/attachment.dart';
import '../storage/asset_storage_service.dart';

/// Сервис чтения изображений из системного буфера обмена Windows без внешних плагинов.
class ClipboardImageService {
  static const _uuid = Uuid();

  /// Возвращает импортированное вложение-картинку, если в буфере обмена Windows
  /// есть изображение (скриншот) или скопированный файл изображения.
  static Future<NodeAttachment?> importFromClipboard(
    AssetStorageService assetStorage,
  ) async {
    if (!Platform.isWindows) return null;

    final tempPath =
        '${Directory.systemTemp.path}${Platform.pathSeparator}memonode_clip_${_uuid.v4()}.png';

    // Пробуем получить растровую картинку или первый файл-картинку из буфера обмена.
    const script = r'''
param([string]$OutPath)
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
if ([System.Windows.Forms.Clipboard]::ContainsImage()) {
  $img = [System.Windows.Forms.Clipboard]::GetImage()
  if ($null -ne $img) {
    $img.Save($OutPath, [System.Drawing.Imaging.ImageFormat]::Png)
    $img.Dispose()
    Write-Output "IMAGE:$OutPath"
    exit 0
  }
}
if ([System.Windows.Forms.Clipboard]::ContainsFileDropList()) {
  $files = [System.Windows.Forms.Clipboard]::GetFileDropList()
  foreach ($f in $files) {
    if ($f -match '\.(png|jpg|jpeg|webp|gif|bmp)$') {
      Write-Output "FILE:$f"
      exit 0
    }
  }
}
Write-Output "NONE"
''';

    final tempScriptPath =
        '${Directory.systemTemp.path}${Platform.pathSeparator}memonode_clip_${_uuid.v4()}.ps1';

    try {
      await File(tempScriptPath).writeAsString(script);
      final result = await Process.run(
        'powershell',
        [
          '-NoProfile',
          '-NonInteractive',
          '-STA',
          '-ExecutionPolicy',
          'Bypass',
          '-File',
          tempScriptPath,
          '-OutPath',
          tempPath,
        ],
      );
      if (result.exitCode != 0) return null;
      final out = result.stdout.toString().trim();
      if (out.startsWith('IMAGE:')) {
        final f = File(tempPath);
        if (!await f.exists()) return null;
        final bytes = await f.readAsBytes();
        final imported = await assetStorage.importLocalFileBytes(
          bytes,
          'screenshot_${DateTime.now().millisecondsSinceEpoch}.png',
        );
        return NodeAttachment(
          id: _uuid.v4(),
          type: AttachmentType.file,
          label: imported.originalName,
          target: imported.assetName,
          isImage: true,
          showAsButton: false,
        );
      }
      if (out.startsWith('FILE:')) {
        final sourcePath = out.substring('FILE:'.length).trim();
        if (sourcePath.isEmpty || !await File(sourcePath).exists()) return null;
        final imported = await assetStorage.importLocalFile(sourcePath);
        return NodeAttachment(
          id: _uuid.v4(),
          type: AttachmentType.file,
          label: imported.originalName,
          target: imported.assetName,
          isImage: true,
          showAsButton: false,
        );
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      try {
        final s = File(tempScriptPath);
        if (await s.exists()) await s.delete();
      } catch (_) {}
      try {
        final t = File(tempPath);
        if (await t.exists()) await t.delete();
      } catch (_) {}
    }
  }
}
