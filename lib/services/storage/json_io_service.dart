import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:uuid/uuid.dart';
import '../../models/attachment.dart';
import '../../models/board.dart';
import 'asset_storage_service.dart';
import 'path_security.dart';

class JsonIoService {
  JsonIoService(this._assetStorage);

  final AssetStorageService _assetStorage;
  static const _uuid = Uuid();

  /// Экспортирует доску в архив `.mnode` (ZIP с `board.json` + папкой `assets/`).
  Future<bool> exportBoard(MindBoard board) async {
    final archive = Archive();

    final jsonBytes = utf8.encode(
      const JsonEncoder.withIndent('  ')
          .convert(board.toJson(includeTombstones: false)),
    );
    archive.addFile(ArchiveFile('board.json', jsonBytes.length, jsonBytes));

    final addedAssets = <String>{};
    for (final node in board.activeNodes) {
      for (final att in node.attachments) {
        if (att.type != AttachmentType.file) continue;
        final safeName = _assetStorage.sanitizeAssetName(att.target);
        if (!addedAssets.add(safeName)) continue;
        final file = _assetStorage.resolveAssetFileSync(safeName);
        if (await file.exists()) {
          final bytes = await file.readAsBytes();
          archive.addFile(
            ArchiveFile('assets/$safeName', bytes.length, bytes),
          );
        }
      }
    }

    final zipBytes = Uint8List.fromList(ZipEncoder().encode(archive));
    final safeName = board.title
        .trim()
        .replaceAll(RegExp(r'[^\wа-яА-ЯёЁ\- ]'), '_')
        .replaceAll(RegExp(r'\s+'), '_');
    final fileName = '${safeName.isEmpty ? 'board' : safeName}.mnode';

    final outputUri = await FilePicker.saveFile(
      dialogTitle: 'Экспорт доски в архив (.mnode)',
      fileName: fileName,
      bytes: zipBytes,
    );

    if (outputUri == null) {
      return false;
    }

    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      final file = File.fromUri(outputUri);
      await PathSecurity.atomicWriteBytes(file, zipBytes);
    }
    return true;
  }

  /// Импортирует доску из архива `.mnode` (или обычного `.json` для совместимости).
  Future<MindBoard?> importBoard() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Импорт доски (.mnode или .json)',
      type: FileType.custom,
      allowedExtensions: const ['mnode', 'zip', 'json'],
    );

    if (files.isEmpty) {
      return null;
    }

    final picked = files.first;
    if (picked.path == null) {
      return null;
    }

    return importBoardFromPath(picked.path!);
  }

  /// Импортирует доску напрямую по пути к файлу `.mnode` или `.json`
  /// с полной защитой от Zip Slip и Zip Bomb.
  Future<MindBoard?> importBoardFromPath(
    String filePath, {
    bool preserveId = false,
  }) async {
    final file = File(filePath);
    if (!await file.exists()) {
      return null;
    }

    final rawBytes = await file.readAsBytes();
    final isZip =
        rawBytes.length >= 2 && rawBytes[0] == 0x50 && rawBytes[1] == 0x4B;

    String jsonString;
    if (isZip) {
      final archive = ZipDecoder().decodeBytes(rawBytes);
      PathSecurity.validateArchive(archive);

      ArchiveFile? boardFile;
      for (final entry in archive) {
        if (!entry.isFile) continue;
        final normalized = entry.name.replaceAll('\\', '/');
        if (normalized == 'board.json') {
          boardFile = entry;
        } else if (normalized.startsWith('assets/')) {
          final rawAsset = normalized.substring('assets/'.length);
          PathSecurity.validateFileName(rawAsset);
          await _assetStorage.writeAssetBytes(
            rawAsset,
            entry.content as List<int>,
          );
        }
      }
      if (boardFile == null) {
        throw const FormatException('В архиве .mnode не найден файл board.json.');
      }
      jsonString = utf8.decode(boardFile.content as List<int>);
    } else {
      jsonString = utf8.decode(rawBytes);
    }

    final decoded = jsonDecode(jsonString);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Некорректный формат файла доски.');
    }

    final imported = MindBoard.fromJson(decoded);
    final resolvedId =
        (preserveId && imported.id.isNotEmpty) ? imported.id : _uuid.v4();
    return imported.copyWith(
      id: resolvedId,
      updatedAt: DateTime.now().toUtc(),
    );
  }
}
