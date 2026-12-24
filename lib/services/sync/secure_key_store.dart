import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'lan_crypto.dart';

class SecureKeyStore {
  SecureKeyStore({
    FlutterSecureStorage? storage,
    bool inMemoryOnly = false,
  })  : _inMemoryOnly = inMemoryOnly,
        _storage = inMemoryOnly
            ? null
            : (storage ?? const FlutterSecureStorage());

  final bool _inMemoryOnly;
  final FlutterSecureStorage? _storage;
  final Map<String, String> _mem = {};

  static const _serverSeedKey = 'memonode_server_x25519_seed';
  static const _clientSeedKey = 'memonode_client_x25519_seed';
  static const _deviceTokenKey = 'memonode_paired_device_token';

  Future<String?> _read(String key) async {
    if (_inMemoryOnly) return _mem[key];
    try {
      return await _storage!.read(key: key);
    } catch (_) {
      return _mem[key];
    }
  }

  Future<void> _write(String key, String value) async {
    _mem[key] = value;
    if (_inMemoryOnly) return;
    try {
      await _storage!.write(key: key, value: value);
    } catch (_) {
      // Fallback в память при недоступности системного хранилища
    }
  }

  Future<void> _delete(String key) async {
    _mem.remove(key);
    if (_inMemoryOnly) return;
    try {
      await _storage!.delete(key: key);
    } catch (_) {}
  }

  Future<SimpleKeyPair> getOrCreateServerKeyPair() async {
    final existing = await _read(_serverSeedKey);
    if (existing != null && existing.isNotEmpty) {
      return LanCrypto.keyPairFromSeedBase64(existing);
    }
    final kp = await LanCrypto.generateX25519KeyPair();
    final seed = await LanCrypto.extractSeedBase64(kp);
    await _write(_serverSeedKey, seed);
    return kp;
  }

  Future<SimpleKeyPair> getOrCreateClientKeyPair() async {
    final existing = await _read(_clientSeedKey);
    if (existing != null && existing.isNotEmpty) {
      return LanCrypto.keyPairFromSeedBase64(existing);
    }
    final kp = await LanCrypto.generateX25519KeyPair();
    final seed = await LanCrypto.extractSeedBase64(kp);
    await _write(_clientSeedKey, seed);
    return kp;
  }

  Future<String?> getPairedDeviceToken() => _read(_deviceTokenKey);

  Future<void> savePairedDeviceToken(String token) =>
      _write(_deviceTokenKey, token);

  Future<void> clearPairedDeviceToken() => _delete(_deviceTokenKey);
}
