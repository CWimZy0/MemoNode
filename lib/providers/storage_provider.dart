import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/storage/asset_storage_service.dart';
import '../services/storage/backup_service.dart';
import '../services/storage/hive_storage_service.dart';
import '../services/storage/json_io_service.dart';
import '../services/sync/secure_key_store.dart';

final hiveStorageProvider = Provider<HiveStorageService>((ref) {
  throw UnimplementedError('hiveStorageProvider must be overridden in main()');
});

final assetStorageProvider = Provider<AssetStorageService>((ref) {
  throw UnimplementedError('assetStorageProvider must be overridden in main()');
});

final backupServiceProvider = Provider<BackupService>((ref) {
  throw UnimplementedError('backupServiceProvider must be overridden in main()');
});

final secureKeyStoreProvider = Provider<SecureKeyStore>((ref) {
  return SecureKeyStore();
});

final jsonIoProvider = Provider<JsonIoService>((ref) {
  return JsonIoService(ref.read(assetStorageProvider));
});
