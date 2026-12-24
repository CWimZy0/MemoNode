import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../models/attachment.dart';
import '../../models/board.dart';
import 'path_security.dart';

enum AttachmentOpenStatus {
  opened,
  unsupportedOnAndroid,
  notFound,
  failed,
}

class AssetStorageService {
  late Directory _assetsDir;
  bool _initialized = false;

  static const _inertExtensionsOnAndroid = {
    '.exe',
    '.msi',
    '.bat',
    '.cmd',
    '.ps1',
    '.apk',
    '.sh',
    '.vbs',
    '.js',
    '.lnk',
    '.dll',
    '.scr',
  };

  Directory get assetsDir => _assetsDir;

  Future<void> init({Directory? overrideDir}) async {
    if (overrideDir != null) {
      _assetsDir = overrideDir;
    } else {
      final docs = await getApplicationDocumentsDirectory();
      _assetsDir = Directory(
        '${docs.path}${Platform.pathSeparator}mind_nodes_assets',
      );
    }
    if (!await _assetsDir.exists()) {
      await _assetsDir.create(recursive: true);
    }
    _initialized = true;
  }

  String sanitizeAssetName(String rawName) =>
      PathSecurity.sanitizeFileName(rawName);

  String resolveAssetPathSync(String assetName) {
    return resolveAssetFileSync(assetName).path;
  }

  File resolveAssetFileSync(String assetName) {
    if (!_initialized) {
      throw StateError('AssetStorageService is not initialized.');
    }
    return PathSecurity.resolveSafeChild(_assetsDir, assetName);
  }

  Future<({String assetName, String originalName, String sha256Hex, int size})>
      importLocalFile(String sourcePath) async {
    final src = File(sourcePath);
    final bytes = await src.readAsBytes();
    final originalName = src.uri.pathSegments.isNotEmpty
        ? Uri.decodeComponent(src.uri.pathSegments.last)
        : sourcePath.split(Platform.pathSeparator).last;
    return importLocalFileBytes(bytes, originalName);
  }

  /// Сохраняет файл атомарно с префиксом первых 8 символов SHA-256 содержимого.
  Future<({String assetName, String originalName, String sha256Hex, int size})>
      importLocalFileBytes(
    List<int> bytes,
    String originalName, {
    String? expectedSha256,
  }) async {
    final digest = sha256.convert(bytes).toString();
    if (expectedSha256 != null &&
        digest.toLowerCase() != expectedSha256.toLowerCase()) {
      throw const PathSecurityException('SHA-256 загруженного файла не совпал.');
    }

    // Проверяем, нет ли уже идентичного файла по полному SHA-256
    final existing = await findAssetBySha256(digest);
    if (existing != null) {
      return (
        assetName: existing,
        originalName: originalName,
        sha256Hex: digest,
        size: bytes.length,
      );
    }

    final sha8 = digest.substring(0, 8);
    final safeOriginal = sanitizeAssetName(originalName);
    final assetName = '${sha8}_$safeOriginal';
    final dst = resolveAssetFileSync(assetName);
    await PathSecurity.atomicWriteBytes(dst, bytes, expectedSha256: digest);
    return (
      assetName: assetName,
      originalName: originalName,
      sha256Hex: digest,
      size: bytes.length,
    );
  }

  Future<void> writeAssetBytes(
    String assetName,
    List<int> bytes, {
    String? expectedSha256,
  }) async {
    final safe = sanitizeAssetName(assetName);
    final dst = resolveAssetFileSync(safe);
    await PathSecurity.atomicWriteBytes(
      dst,
      bytes,
      expectedSha256: expectedSha256,
    );
  }

  Future<String?> computeAssetSha256(String assetName) async {
    try {
      final f = resolveAssetFileSync(assetName);
      if (!await f.exists()) return null;
      final bytes = await f.readAsBytes();
      return sha256.convert(bytes).toString();
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, String>> listAssetSha256Map() async {
    if (!_initialized || !await _assetsDir.exists()) return const {};
    final map = <String, String>{};
    await for (final entity in _assetsDir.list()) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      if (name.endsWith('.tmp') || name.endsWith('.part')) continue;
      if (FileSystemEntity.isLinkSync(entity.path)) continue;
      final bytes = await entity.readAsBytes();
      final hash = sha256.convert(bytes).toString();
      map[hash] = name;
    }
    return map;
  }

  Future<String?> findAssetBySha256(String targetSha256) async {
    final lower = targetSha256.toLowerCase();
    final map = await listAssetSha256Map();
    return map[lower];
  }

  /// Поиск «осиротевших» файлов, на которые не ссылается ни одна доска (для ручной очистки).
  Future<List<String>> findOrphanAssets(List<MindBoard> boards) async {
    if (!_initialized || !await _assetsDir.exists()) return const [];
    final referenced = <String>{};
    for (final b in boards) {
      for (final n in b.nodes) {
        for (final a in n.attachments) {
          if (a.type == AttachmentType.file) {
            referenced.add(sanitizeAssetName(a.target));
          }
        }
      }
    }
    final orphans = <String>[];
    await for (final entity in _assetsDir.list()) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      if (name.endsWith('.tmp') || name.endsWith('.part')) continue;
      if (!referenced.contains(name)) {
        orphans.add(name);
      }
    }
    return orphans;
  }

  Future<int> deleteOrphanAssets(List<String> fileNames) async {
    var deleted = 0;
    for (final name in fileNames) {
      try {
        final f = resolveAssetFileSync(name);
        if (await f.exists()) {
          await f.delete();
          deleted++;
        }
      } catch (_) {}
    }
    return deleted;
  }

  bool isUnsupportedOnAndroid(String fileName) {
    if (!Platform.isAndroid) return false;
    final lower = fileName.toLowerCase();
    for (final ext in _inertExtensionsOnAndroid) {
      if (lower.endsWith(ext)) return true;
    }
    return false;
  }

  Future<AttachmentOpenStatus> openAttachment(NodeAttachment attachment) async {
    if (attachment.type == AttachmentType.link) {
      return openUrl(attachment.target);
    }
    if (isUnsupportedOnAndroid(attachment.target) ||
        isUnsupportedOnAndroid(attachment.label)) {
      return AttachmentOpenStatus.unsupportedOnAndroid;
    }
    try {
      final file = resolveAssetFileSync(attachment.target);
      if (!await file.exists()) {
        return AttachmentOpenStatus.notFound;
      }
      return await openLocalFile(file.path);
    } catch (_) {
      return AttachmentOpenStatus.failed;
    }
  }

  Future<AttachmentOpenStatus> openHref(
    String href,
    List<NodeAttachment> attachments,
  ) async {
    if (href.startsWith('file:')) {
      final id = href.substring(5);
      final found = attachments.where((a) => a.id == id).firstOrNull;
      if (found == null) return AttachmentOpenStatus.notFound;
      return openAttachment(found);
    }
    return openUrl(href);
  }

  Future<AttachmentOpenStatus> openUrl(String rawUrl) async {
    var normalized = rawUrl.trim();
    if (!normalized.contains('://')) {
      normalized = 'https://$normalized';
    }
    final uri = Uri.tryParse(normalized);
    if (uri == null) return AttachmentOpenStatus.failed;
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      return ok ? AttachmentOpenStatus.opened : AttachmentOpenStatus.failed;
    } catch (_) {
      return AttachmentOpenStatus.failed;
    }
  }

  Future<AttachmentOpenStatus> openLocalFile(String filePath) async {
    if (isUnsupportedOnAndroid(filePath)) {
      return AttachmentOpenStatus.unsupportedOnAndroid;
    }
    try {
      if (Platform.isWindows) {
        await Process.run('cmd', ['/c', 'start', '', filePath]);
        return AttachmentOpenStatus.opened;
      }
      final ok = await launchUrl(
        Uri.file(filePath),
        mode: LaunchMode.externalApplication,
      );
      return ok
          ? AttachmentOpenStatus.opened
          : AttachmentOpenStatus.unsupportedOnAndroid;
    } catch (_) {
      return Platform.isAndroid
          ? AttachmentOpenStatus.unsupportedOnAndroid
          : AttachmentOpenStatus.failed;
    }
  }
}
