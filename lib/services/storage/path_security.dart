import 'dart:io';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';

class PathSecurityException implements Exception {
  const PathSecurityException(this.message);
  final String message;

  @override
  String toString() => 'PathSecurityException: $message';
}

class PathSecurity {
  static final RegExp _windowsReserved = RegExp(
    r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\..*)?$',
    caseSensitive: false,
  );

  static const int maxZipEntries = 500;
  static const int maxZipUncompressedBytes = 250 * 1024 * 1024; // 250 MB

  /// Проверяет, является ли имя файла безопасным (без path traversal,
  /// абсолютных путей и зарезервированных имён Windows).
  static void validateFileName(String rawName) {
    final trimmed = rawName.trim();
    if (trimmed.isEmpty || trimmed == '.' || trimmed == '..') {
      throw const PathSecurityException('Пустое или недопустимое имя файла.');
    }
    if (trimmed.contains('..') ||
        trimmed.contains('/') ||
        trimmed.contains('\\') ||
        trimmed.contains(':')) {
      throw PathSecurityException(
        'Обнаружена попытка обхода пути (path traversal): $rawName',
      );
    }
    if (_windowsReserved.hasMatch(trimmed)) {
      throw PathSecurityException(
        'Зарезервированное имя файла Windows запрещено: $rawName',
      );
    }
  }

  /// Санитизирует произвольное имя файла для безопасного хранения в `assets/`.
  static String sanitizeFileName(String rawName) {
    final normalized = rawName.replaceAll('\\', '/');
    var base = normalized.split('/').last.trim();
    base = base.replaceAll(RegExp(r'[^\wа-яА-ЯёЁ\.\- ]'), '_');
    base = base.replaceAll('..', '_');
    if (base.isEmpty || base == '.' || _windowsReserved.hasMatch(base)) {
      base = 'file_$base';
    }
    if (base.length > 120) {
      base = base.substring(base.length - 120);
    }
    return base;
  }

  /// Проверяет, что целевой файл находится строго внутри [baseDir]
  /// и не является симлинком/junction.
  static File resolveSafeChild(Directory baseDir, String fileName) {
    validateFileName(fileName);
    final baseCanonical = _normalizePath(baseDir.absolute.path);
    final candidatePath = '$baseCanonical${Platform.pathSeparator}$fileName';

    if (FileSystemEntity.isLinkSync(candidatePath)) {
      throw PathSecurityException(
        'Символические ссылки и junctions запрещены: $fileName',
      );
    }

    final candidateCanonical = _normalizePath(File(candidatePath).absolute.path);
    final expectedPrefix = baseCanonical.endsWith(Platform.pathSeparator)
        ? baseCanonical
        : '$baseCanonical${Platform.pathSeparator}';

    final sameRoot = Platform.isWindows
        ? candidateCanonical
            .toLowerCase()
            .startsWith(expectedPrefix.toLowerCase())
        : candidateCanonical.startsWith(expectedPrefix);

    if (!sameRoot) {
      throw PathSecurityException(
        'Путь выходит за пределы разрешённого каталога: $fileName',
      );
    }
    return File(candidateCanonical);
  }

  /// Проверяет все записи ZIP-архива от Zip Slip и Zip Bomb.
  static void validateArchive(
    Archive archive, {
    int maxEntries = maxZipEntries,
    int maxTotalBytes = maxZipUncompressedBytes,
  }) {
    if (archive.length > maxEntries) {
      throw PathSecurityException(
        'Архив содержит слишком много файлов (${archive.length} > $maxEntries).',
      );
    }
    var totalBytes = 0;
    for (final entry in archive) {
      final name = entry.name.replaceAll('\\', '/');
      if (name.startsWith('/') ||
          name.contains('..') ||
          RegExp(r'^[a-zA-Z]:').hasMatch(name)) {
        throw PathSecurityException(
          'Обнаружен Zip Slip в записи архива: ${entry.name}',
        );
      }
      if (entry.isFile) {
        final baseName = name.split('/').last;
        if (baseName.isNotEmpty && _windowsReserved.hasMatch(baseName)) {
          throw PathSecurityException(
            'Зарезервированное имя файла Windows в архиве: ${entry.name}',
          );
        }
        final size = entry.size;
        if (size < 0 || size > maxTotalBytes) {
          throw PathSecurityException(
            'Подозрительный размер файла в архиве (Zip Bomb): ${entry.name}',
          );
        }
        totalBytes += size;
        if (totalBytes > maxTotalBytes) {
          throw PathSecurityException(
            'Превышен лимит распакованного размера архива (Zip Bomb).',
          );
        }
      }
    }
  }

  /// Атомарная запись файла: `.tmp` -> flush -> проверка SHA-256 -> rename.
  static Future<void> atomicWriteBytes(
    File target,
    List<int> bytes, {
    String? expectedSha256,
  }) async {
    final actualSha = sha256.convert(bytes).toString();
    if (expectedSha256 != null &&
        actualSha.toLowerCase() != expectedSha256.toLowerCase()) {
      throw const PathSecurityException('Контрольная сумма SHA-256 не совпала.');
    }

    await target.parent.create(recursive: true);
    final tmp = File(
      '${target.path}.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    final raf = await tmp.open(mode: FileMode.write);
    try {
      await raf.writeFrom(bytes);
      await raf.flush();
    } finally {
      await raf.close();
    }

    // Проверяем, что записанный tmp совпадает по SHA-256
    final writtenBytes = await tmp.readAsBytes();
    final writtenSha = sha256.convert(writtenBytes).toString();
    if (writtenSha != actualSha) {
      if (await tmp.exists()) await tmp.delete();
      throw const PathSecurityException('Ошибка верификации записи на диск.');
    }

    if (Platform.isWindows && await target.exists()) {
      await target.delete();
    }
    await tmp.rename(target.path);
  }

  /// Ограничивает права доступа к файлу на Windows текущим пользователем (icacls).
  static Future<void> restrictWindowsFileAcl(File file) async {
    if (!Platform.isWindows) return;
    final user = Platform.environment['USERNAME'];
    if (user == null || user.isEmpty) return;
    try {
      await Process.run('icacls', [
        file.path,
        '/inheritance:r',
        '/grant:r',
        '$user:(R,W)',
      ]);
    } catch (_) {
      // Игнорируем, если icacls недоступен
    }
  }

  static String _normalizePath(String p) {
    final sep = Platform.pathSeparator;
    return p.replaceAll('/', sep).replaceAll('\\', sep);
  }
}
