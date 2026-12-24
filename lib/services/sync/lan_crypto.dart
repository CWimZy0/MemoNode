import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart' as dart_crypto;
import 'package:cryptography/cryptography.dart';

class LanCryptoException implements Exception {
  const LanCryptoException(this.message);
  final String message;

  @override
  String toString() => 'LanCryptoException: $message';
}

class SessionKeys {
  const SessionKeys({
    required this.clientToServer,
    required this.serverToClient,
  });

  final SecretKey clientToServer;
  final SecretKey serverToClient;
}

class ReplayWindow {
  ReplayWindow({this.windowSize = 64});

  final int windowSize;
  int _highestSeq = 0;
  final Set<int> _seen = {};

  /// Возвращает `true`, если [seq] валиден (не повтор и не слишком старый).
  bool accept(int seq) {
    if (seq <= 0) return false;
    if (_seen.contains(seq)) return false;
    if (_highestSeq > 0 && seq <= _highestSeq - windowSize) {
      return false;
    }
    _seen.add(seq);
    if (seq > _highestSeq) {
      _highestSeq = seq;
      _seen.removeWhere((s) => s <= _highestSeq - windowSize);
    }
    return true;
  }
}

class LanCrypto {
  static final X25519 _x25519 = X25519();
  static final Chacha20 _aead = Chacha20.poly1305Aead();
  static final Hkdf _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
  static final Random _secureRandom = Random.secure();

  static Uint8List randomBytes(int length) {
    final out = Uint8List(length);
    for (var i = 0; i < length; i++) {
      out[i] = _secureRandom.nextInt(256);
    }
    return out;
  }

  /// Криптостойкий случайный токен (по умолчанию 256 бит, base64url без паддинга).
  static String generateSecureToken([int byteLength = 32]) {
    return base64UrlEncode(randomBytes(byteLength)).replaceAll('=', '');
  }

  /// 6-значный цифровой код спаривания.
  static String generateSixDigitCode() {
    final value = _secureRandom.nextInt(1000000);
    return value.toString().padLeft(6, '0');
  }

  static String sha256Hex(List<int> bytes) =>
      dart_crypto.sha256.convert(bytes).toString();

  static String sha256String(String text) => sha256Hex(utf8.encode(text));

  /// Сравнение строк/токенов в константном времени.
  static bool constantTimeEquals(String a, String b) {
    final ba = utf8.encode(a);
    final bb = utf8.encode(b);
    if (ba.length != bb.length) return false;
    var diff = 0;
    for (var i = 0; i < ba.length; i++) {
      diff |= ba[i] ^ bb[i];
    }
    return diff == 0;
  }

  static Future<SimpleKeyPair> generateX25519KeyPair() async {
    return _x25519.newKeyPair();
  }

  static Future<SimpleKeyPair> keyPairFromSeedBase64(String seedB64) async {
    final seed = base64Decode(seedB64);
    return _x25519.newKeyPairFromSeed(seed);
  }

  static Future<String> extractSeedBase64(SimpleKeyPair keyPair) async {
    final seed = await keyPair.extractPrivateKeyBytes();
    return base64Encode(seed);
  }

  static Future<String> extractPublicKeyBase64(SimpleKeyPair keyPair) async {
    final pub = await keyPair.extractPublicKey();
    return base64Encode(pub.bytes);
  }

  static SimplePublicKey publicKeyFromBase64(String b64) {
    return SimplePublicKey(base64Decode(b64), type: KeyPairType.x25519);
  }

  /// Короткий идентификатор сервера (16 hex-символов SHA-256 публичного ключа).
  static String serverIdFromPubKey(String pubKeyB64) {
    return sha256Hex(base64Decode(pubKeyB64)).substring(0, 16);
  }

  /// Короткий отпечаток ключа (6 символов) для визуального подтверждения.
  static String keyFingerprint6(String pubKeyB64) {
    return sha256Hex(base64Decode(pubKeyB64)).substring(0, 6).toUpperCase();
  }

  /// Вычисляет направленные ключи сессии клиент→сервер и сервер→клиент
  /// через X25519 + HKDF-SHA256 с одноразовым [serverNonce].
  static Future<SessionKeys> deriveSessionKeys({
    required SimpleKeyPair localKeyPair,
    required SimplePublicKey remotePublicKey,
    required List<int> serverNonce,
  }) async {
    final shared = await _x25519.sharedSecretKey(
      keyPair: localKeyPair,
      remotePublicKey: remotePublicKey,
    );
    final c2s = await _hkdf.deriveKey(
      secretKey: shared,
      nonce: serverNonce,
      info: utf8.encode('memonode-v1-c2s'),
    );
    final s2c = await _hkdf.deriveKey(
      secretKey: shared,
      nonce: serverNonce,
      info: utf8.encode('memonode-v1-s2c'),
    );
    return SessionKeys(clientToServer: c2s, serverToClient: s2c);
  }

  /// Вычисляет 6-символьный SAS-код из общего секрета X25519, обоих публичных ключей
  /// и 6-значного кода спаривания (защита от MITM в LAN).
  static Future<String> computeSasCode({
    required SimpleKeyPair localKeyPair,
    required SimplePublicKey remotePublicKey,
    required String pubServerB64,
    required String pubClientB64,
    required String pairingCode,
  }) async {
    final shared = await _x25519.sharedSecretKey(
      keyPair: localKeyPair,
      remotePublicKey: remotePublicKey,
    );
    final derived = await _hkdf.deriveKey(
      secretKey: shared,
      nonce: utf8.encode(pairingCode),
      info: utf8.encode('memonode-sas-v1|$pubServerB64|$pubClientB64'),
    );
    final bytes = await derived.extractBytes();
    final hex = sha256Hex(bytes).substring(0, 6).toUpperCase();
    return hex;
  }

  /// Шифрует произвольные байты в AEAD-конверт (ChaCha20-Poly1305, 96-bit nonce + AAD).
  static Future<Map<String, dynamic>> encryptEnvelope({
    required SecretKey key,
    required List<int> plaintext,
    required String deviceId,
    required String sessionId,
    required int seq,
    String? extraAad,
  }) async {
    final nonce = randomBytes(12);
    final aad = _buildAad(deviceId, sessionId, seq, extraAad: extraAad);
    final box = await _aead.encrypt(
      plaintext,
      secretKey: key,
      nonce: nonce,
      aad: aad,
    );
    return {
      'v': 1,
      'deviceId': deviceId,
      'sessionId': sessionId,
      'seq': seq,
      'nonce': base64Encode(nonce),
      'ct': base64Encode(box.cipherText),
      'mac': base64Encode(box.mac.bytes),
    };
  }

  /// Дешифрует и проверяет целостность AEAD-конверта (отклоняет tampered-пакеты).
  static Future<Uint8List> decryptEnvelope({
    required SecretKey key,
    required Map<String, dynamic> envelope,
    required String expectedDeviceId,
    required String expectedSessionId,
    String? extraAad,
    ReplayWindow? replayWindow,
  }) async {
    final v = (envelope['v'] as num?)?.toInt();
    final deviceId = envelope['deviceId']?.toString() ?? '';
    final sessionId = envelope['sessionId']?.toString() ?? '';
    final seq = (envelope['seq'] as num?)?.toInt() ?? 0;

    if (v != 1 ||
        deviceId != expectedDeviceId ||
        sessionId != expectedSessionId) {
      throw const LanCryptoException('Некорректные метаданные AEAD-конверта.');
    }

    if (replayWindow != null && !replayWindow.accept(seq)) {
      throw const LanCryptoException('Обнаружен повтор пакета (replay).');
    }

    try {
      final nonce = base64Decode(envelope['nonce']?.toString() ?? '');
      final ct = base64Decode(envelope['ct']?.toString() ?? '');
      final macBytes = base64Decode(envelope['mac']?.toString() ?? '');
      final aad = _buildAad(deviceId, sessionId, seq, extraAad: extraAad);

      final clear = await _aead.decrypt(
        SecretBox(ct, nonce: nonce, mac: Mac(macBytes)),
        secretKey: key,
        aad: aad,
      );
      return Uint8List.fromList(clear);
    } on SecretBoxAuthenticationError {
      throw const LanCryptoException('Нарушена целостность пакета (tampered MAC).');
    } catch (e) {
      if (e is LanCryptoException) rethrow;
      throw LanCryptoException('Ошибка дешифрования: $e');
    }
  }

  static List<int> _buildAad(
    String deviceId,
    String sessionId,
    int seq, {
    String? extraAad,
  }) {
    final base = 'v1|$deviceId|$sessionId|$seq';
    return utf8.encode(extraAad == null ? base : '$base|$extraAad');
  }
}
