import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'lan_crypto.dart';

class PairingRequest {
  const PairingRequest({
    required this.deviceId,
    required this.deviceName,
    required this.devicePubKey,
    required this.fingerprintOrSas,
    required this.isSasMode,
  });

  final String deviceId;
  final String deviceName;
  final String devicePubKey;
  final String fingerprintOrSas;
  final bool isSasMode;
}

class ActivePairingSession {
  ActivePairingSession({
    required this.pairToken,
    required this.sixDigitCode,
    required this.expiresAt,
  });

  final String pairToken;
  final String sixDigitCode;
  final DateTime expiresAt;
  int failedAttempts = 0;
  bool consumed = false;

  bool get isExpired => DateTime.now().toUtc().isAfter(expiresAt);
  bool get isLocked => failedAttempts >= 5;
  bool get isValid => !consumed && !isExpired && !isLocked;
}

class PairingManager {
  static const Duration tokenTtl = Duration(minutes: 2);
  static const Duration cooldownDuration = Duration(seconds: 60);
  static const int maxAttempts = 5;

  ActivePairingSession? _current;
  DateTime? _cooldownUntil;

  /// Callback для показа диалога подтверждения на ПК.
  /// Если null (например, в автотестах), можно задать autoApprove.
  Future<bool> Function(PairingRequest request)? onApprovalRequired;

  ActivePairingSession? get currentSession => _current;

  bool get isPairingOpen => _current?.isValid ?? false;

  bool get isInCooldown =>
      _cooldownUntil != null &&
      DateTime.now().toUtc().isBefore(_cooldownUntil!);

  /// Открывает новое окно спаривания (QR + 6-значный код) на 2 минуты.
  ActivePairingSession startPairing({Duration? customTtl}) {
    final session = ActivePairingSession(
      pairToken: LanCrypto.generateSecureToken(24),
      sixDigitCode: LanCrypto.generateSixDigitCode(),
      expiresAt: DateTime.now().toUtc().add(customTtl ?? tokenTtl),
    );
    _current = session;
    return session;
  }

  void cancelPairing() {
    _current = null;
  }

  /// Проверяет pairToken (Режим A — QR). После 5 ошибок сжигает токен + cooldown.
  String? validatePairToken(String candidate) {
    if (isInCooldown) {
      return 'Слишком много попыток. Повторите позже.';
    }
    final s = _current;
    if (s == null || s.consumed) {
      return 'Спаривание не активно или токен уже использован.';
    }
    if (s.isExpired) {
      _current = null;
      return 'Срок действия QR-кода истёк.';
    }
    if (!LanCrypto.constantTimeEquals(s.pairToken, candidate)) {
      s.failedAttempts++;
      if (s.failedAttempts >= maxAttempts) {
        _current = null;
        _cooldownUntil = DateTime.now().toUtc().add(cooldownDuration);
        return 'Превышен лимит попыток. Код аннулирован.';
      }
      return 'Неверный токен спаривания.';
    }
    return null;
  }

  /// Проверяет 6-значный код (Режим B). После 5 ошибок сжигает код + cooldown.
  String? validateSixDigitCode(String candidate) {
    if (isInCooldown) {
      return 'Слишком много попыток. Повторите позже.';
    }
    final s = _current;
    if (s == null || s.consumed) {
      return 'Спаривание не активно или код уже использован.';
    }
    if (s.isExpired) {
      _current = null;
      return 'Срок действия 6-значного кода истёк.';
    }
    if (!LanCrypto.constantTimeEquals(s.sixDigitCode, candidate.trim())) {
      s.failedAttempts++;
      if (s.failedAttempts >= maxAttempts) {
        _current = null;
        _cooldownUntil = DateTime.now().toUtc().add(cooldownDuration);
        return 'Превышен лимит попыток (5). Код аннулирован.';
      }
      return 'Неверный 6-значный код.';
    }
    return null;
  }

  void markConsumed() {
    if (_current != null) {
      _current!.consumed = true;
      _current = null;
    }
  }

  /// Возвращает реальные локальные IPv4-адреса, отфильтровывая loopback и виртуальные адаптеры
  /// (WSL, Hyper-V, vEthernet, Docker, VMware, VirtualBox), если доступны обычные Wi-Fi/Ethernet.
  static Future<List<String>> detectLocalIpv4Addresses() async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
      includeLinkLocal: false,
    );
    final preferred = <String>[];
    final fallback = <String>[];

    final virtualPattern = RegExp(
      r'(wsl|hyper-v|vethernet|docker|vmware|virtualbox|vbox|hamachi|zerotier|tailscale|loopback)',
      caseSensitive: false,
    );

    for (final iface in interfaces) {
      final isVirtual = virtualPattern.hasMatch(iface.name);
      for (final addr in iface.addresses) {
        final ip = addr.address;
        if (ip.startsWith('127.') || ip.startsWith('169.254.')) continue;
        if (isVirtual) {
          fallback.add(ip);
        } else {
          preferred.add(ip);
        }
      }
    }
    return preferred.isNotEmpty ? preferred : fallback;
  }
}

/// Лёгкий UDP Broadcast Beacon на отдельном порту (47823).
/// Рассылает ТОЛЬКО минимальный публичный анонс без токенов и досок.
class LanDiscoveryService {
  static const int beaconPort = 47823;

  RawDatagramSocket? _broadcaster;
  Timer? _timer;

  Future<void> startBroadcasting({
    required String serverId,
    required String serverName,
    required int lanPort,
    required bool Function() isPairingOpen,
  }) async {
    await stopBroadcasting();
    try {
      final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      _broadcaster = socket;

      void sendOnce() {
        final payload = jsonEncode({
          'v': 1,
          'serverIdPrefix':
              serverId.length >= 8 ? serverId.substring(0, 8) : serverId,
          'name': serverName,
          'port': lanPort,
          'pairingOpen': isPairingOpen(),
        });
        try {
          socket.send(
            utf8.encode(payload),
            InternetAddress('255.255.255.255'),
            beaconPort,
          );
        } catch (_) {}
      }

      sendOnce();
      _timer = Timer.periodic(const Duration(seconds: 3), (_) => sendOnce());
    } catch (e) {
      debugPrint('UDP beacon unavailable: $e');
    }
  }

  Future<void> stopBroadcasting() async {
    _timer?.cancel();
    _timer = null;
    _broadcaster?.close();
    _broadcaster = null;
  }

  /// Однократный поиск ПК в локальной подсети (на Android при смене IP по DHCP или спаривании).
  static Future<List<({String host, int port, String name, String serverIdPrefix, bool pairingOpen})>>
      discoverServers({
    Duration timeout = const Duration(seconds: 3),
    String? filterServerIdPrefix,
  }) async {
    final found = <String, ({String host, int port, String name, String serverIdPrefix, bool pairingOpen})>{};
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        beaconPort,
        reuseAddress: true,
      );
      final completer = Completer<void>();
      final sub = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final dg = socket?.receive();
        if (dg == null) return;
        try {
          final decoded = jsonDecode(utf8.decode(dg.data));
          if (decoded is! Map<String, dynamic>) return;
          if (decoded['v'] != 1) return;
          final prefix = decoded['serverIdPrefix']?.toString() ?? '';
          if (filterServerIdPrefix != null &&
              !prefix.startsWith(filterServerIdPrefix) &&
              !filterServerIdPrefix.startsWith(prefix)) {
            return;
          }
          final port = (decoded['port'] as num?)?.toInt() ?? 47822;
          final name = decoded['name']?.toString() ?? 'ПК';
          final pairingOpen = decoded['pairingOpen'] as bool? ?? false;
          final host = dg.address.address;
          found['$host:$port'] = (
            host: host,
            port: port,
            name: name,
            serverIdPrefix: prefix,
            pairingOpen: pairingOpen,
          );
          if (filterServerIdPrefix != null && !completer.isCompleted) {
            completer.complete();
          }
        } catch (_) {}
      });

      await Future.any([
        completer.future,
        Future<void>.delayed(timeout),
      ]);
      await sub.cancel();
    } catch (_) {
    } finally {
      socket?.close();
    }
    return found.values.toList();
  }
}
