import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../data/database.dart';
import 'app_settings_service.dart';

typedef JsonMap = Map<String, dynamic>;

enum SyncDirection { bidirectional, receiveOnly, sendOnly }
enum SyncAudioMode { wifiFull, cloudOnly }

class PairedDevice {
  final String deviceId;
  final String nickname;
  final String platform;
  final String authToken;
  final bool autoSync;
  final SyncDirection direction;
  final SyncAudioMode audioMode;
  final String? lastIp;
  final int? lastPort;
  final DateTime? lastSyncedAt;
  final String? lastSummary;

  const PairedDevice({
    required this.deviceId,
    required this.nickname,
    required this.platform,
    required this.authToken,
    this.autoSync = false,
    this.direction = SyncDirection.bidirectional,
    this.audioMode = SyncAudioMode.wifiFull,
    this.lastIp,
    this.lastPort,
    this.lastSyncedAt,
    this.lastSummary,
  });

  PairedDevice copyWith({
    String? nickname,
    String? platform,
    String? authToken,
    bool? autoSync,
    SyncDirection? direction,
    SyncAudioMode? audioMode,
    String? lastIp,
    int? lastPort,
    DateTime? lastSyncedAt,
    String? lastSummary,
  }) {
    return PairedDevice(
      deviceId: deviceId,
      nickname: nickname ?? this.nickname,
      platform: platform ?? this.platform,
      authToken: authToken ?? this.authToken,
      autoSync: autoSync ?? this.autoSync,
      direction: direction ?? this.direction,
      audioMode: audioMode ?? this.audioMode,
      lastIp: lastIp ?? this.lastIp,
      lastPort: lastPort ?? this.lastPort,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      lastSummary: lastSummary ?? this.lastSummary,
    );
  }

  JsonMap toJson() => {
        'deviceId': deviceId,
        'nickname': nickname,
        'platform': platform,
        'authToken': authToken,
        'autoSync': autoSync,
        'direction': direction.name,
        'audioMode': audioMode.name,
        'lastIp': lastIp,
        'lastPort': lastPort,
        'lastSyncedAt': lastSyncedAt?.toIso8601String(),
        'lastSummary': lastSummary,
      };

  factory PairedDevice.fromJson(JsonMap json) {
    final dirName = json['direction']?.toString();
    final modeName = json['audioMode']?.toString();
    return PairedDevice(
      deviceId: (json['deviceId'] ?? '').toString(),
      nickname: (json['nickname'] ?? 'Dispositivo').toString(),
      platform: (json['platform'] ?? 'unknown').toString(),
      authToken: (json['authToken'] ?? '').toString(),
      autoSync: json['autoSync'] == true,
      direction: SyncDirection.values.firstWhere(
        (d) => d.name == dirName,
        orElse: () => SyncDirection.bidirectional,
      ),
      audioMode: SyncAudioMode.values.firstWhere(
        (m) => m.name == modeName,
        orElse: () => SyncAudioMode.wifiFull,
      ),
      lastIp: json['lastIp']?.toString(),
      lastPort: (json['lastPort'] as num?)?.toInt(),
      lastSyncedAt: json['lastSyncedAt'] != null
          ? DateTime.tryParse(json['lastSyncedAt'].toString())
          : null,
      lastSummary: json['lastSummary']?.toString(),
    );
  }
}

class OnlinePeer {
  final String deviceId;
  final String name;
  final String platform;
  final String ip;
  final int port;
  final DateTime lastSeen;

  const OnlinePeer({
    required this.deviceId,
    required this.name,
    required this.platform,
    required this.ip,
    required this.port,
    required this.lastSeen,
  });
}

class PairingInfo {
  final String deviceId;
  final String name;
  final String platform;
  final String ip;
  final int port;
  final String pin;

  const PairingInfo({
    required this.deviceId,
    required this.name,
    required this.platform,
    required this.ip,
    required this.port,
    required this.pin,
  });

  String toQrPayload() => jsonEncode({
        'app': 'mi_musica_sync',
        'v': 2,
        'id': deviceId,
        'name': name,
        'platform': platform,
        'ip': ip,
        'port': port,
      });

  static PairingInfo? tryParseQr(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! JsonMap) return null;
      if (decoded['app'] != 'mi_musica_sync') return null;
      final ip = decoded['ip']?.toString().trim() ?? '';
      final port = (decoded['port'] as num?)?.toInt() ?? 0;
      if (ip.isEmpty || port <= 0) return null;
      return PairingInfo(
        deviceId: (decoded['id'] ?? '').toString(),
        name: (decoded['name'] ?? 'Dispositivo').toString(),
        platform: (decoded['platform'] ?? 'unknown').toString(),
        ip: ip,
        port: port,
        pin: '',
      );
    } catch (_) {
      return null;
    }
  }
}

class SyncProgress {
  final bool isActive;
  final String? peerDeviceId;
  final String statusMessage;
  final int currentStep;
  final int totalSteps;
  final int transferredBytes;

  const SyncProgress({
    this.isActive = false,
    this.peerDeviceId,
    this.statusMessage = '',
    this.currentStep = 0,
    this.totalSteps = 0,
    this.transferredBytes = 0,
  });

  double? get fraction =>
      totalSteps > 0 ? (currentStep / totalSteps).clamp(0.0, 1.0) : null;

  SyncProgress copyWith({
    bool? isActive,
    String? peerDeviceId,
    String? statusMessage,
    int? currentStep,
    int? totalSteps,
    int? transferredBytes,
  }) {
    return SyncProgress(
      isActive: isActive ?? this.isActive,
      peerDeviceId: peerDeviceId ?? this.peerDeviceId,
      statusMessage: statusMessage ?? this.statusMessage,
      currentStep: currentStep ?? this.currentStep,
      totalSteps: totalSteps ?? this.totalSteps,
      transferredBytes: transferredBytes ?? this.transferredBytes,
    );
  }
}

class SyncResult {
  final int foldersAdded;
  final int playlistsAdded;
  final int songsAdded;
  final int lyricsAdded;
  final int audioDownloaded;
  final int audioUploaded;
  final int coversSynced;

  const SyncResult({
    this.foldersAdded = 0,
    this.playlistsAdded = 0,
    this.songsAdded = 0,
    this.lyricsAdded = 0,
    this.audioDownloaded = 0,
    this.audioUploaded = 0,
    this.coversSynced = 0,
  });

  String buildShortSummary() {
    final parts = <String>[];
    if (playlistsAdded > 0) parts.add('+$playlistsAdded playlists');
    if (songsAdded > 0) parts.add('+$songsAdded canciones');
    if (audioDownloaded > 0) parts.add('↓$audioDownloaded audios');
    if (audioUploaded > 0) parts.add('↑$audioUploaded audios');
    if (lyricsAdded > 0) parts.add('+$lyricsAdded letras');
    return parts.isEmpty ? 'Todo actualizado' : parts.join(', ');
  }
}

class _SnapshotMergeOutput {
  final int foldersAdded;
  final int playlistsAdded;
  final int songsAdded;
  final int lyricsAdded;
  final Map<String, String> neededAudioRemoteToLocal;
  final Map<String, String> neededCoverRemoteToLocal;

  const _SnapshotMergeOutput({
    required this.foldersAdded,
    required this.playlistsAdded,
    required this.songsAdded,
    required this.lyricsAdded,
    required this.neededAudioRemoteToLocal,
    required this.neededCoverRemoteToLocal,
  });
}

class SyncService extends ChangeNotifier {
  static const int _preferredHttpPort = 45890;
  static const int _discoveryUdpPort = 45891;
  static const Duration _autoSyncCooldown = Duration(seconds: 75);

  final AppDatabase _db;
  final AppSettingsService _settings;
  final Uuid _uuid = const Uuid();
  final StreamController<String> _notificationController =
      StreamController<String>.broadcast();

  File? _configFile;
  bool _isInitialized = false;

  String _deviceId = '';
  String _deviceName = '';
  bool _discoveryEnabled = true;
  bool _notifyOnAutoSync = true;
  final List<PairedDevice> _pairedDevices = [];

  HttpServer? _httpServer;
  int? _httpPort;
  String? _localIp;

  RawDatagramSocket? _udpSocket;
  Timer? _broadcastTimer;
  Timer? _peerCleanupTimer;
  final Map<String, OnlinePeer> _onlinePeers = {};
  final Map<String, DateTime> _lastAutoSyncAttempt = {};
  final Set<String> _verifiedPeerSessions = {};

  String? _activePairingPin;
  DateTime? _pairingPinExpiresAt;

  SyncProgress _progress = const SyncProgress();
  bool _cancelRequested = false;

  bool get isInitialized => _isInitialized;
  String get deviceId => _deviceId;
  String get deviceName => _deviceName;
  String get currentPlatform => Platform.isAndroid
      ? 'android'
      : (Platform.isWindows
          ? 'windows'
          : (Platform.isMacOS ? 'macos' : 'linux'));
  bool get discoveryEnabled => _discoveryEnabled;
  bool get notifyOnAutoSync => _notifyOnAutoSync;
  bool get isServerRunning => _httpServer != null;
  int? get httpPort => _httpPort;
  String? get localIp => _localIp;
  List<PairedDevice> get pairedDevices => List.unmodifiable(_pairedDevices);
  SyncProgress get progress => _progress;
  bool get isSyncing => _progress.isActive;
  Stream<String> get notificationStream => _notificationController.stream;

  SyncService(this._db, this._settings) {
    unawaited(_init());
  }

  OnlinePeer? getOnlinePeer(String deviceId) => _onlinePeers[deviceId];
  bool isDeviceOnline(String deviceId) => _onlinePeers.containsKey(deviceId);

  List<OnlinePeer> get nearbyUnpairedPeers {
    final pairedIds = _pairedDevices.map((d) => d.deviceId).toSet();
    return _onlinePeers.values
        .where((peer) => !pairedIds.contains(peer.deviceId))
        .toList();
  }

  PairedDevice? _findPairedDevice(String id) {
    for (final dev in _pairedDevices) {
      if (dev.deviceId == id) return dev;
    }
    return null;
  }

  Future<void> _init() async {
    try {
      await _loadConfig();
      await refreshLocalIp();
      if (_discoveryEnabled) {
        await startLocalNetworkServices();
      }
    } catch (e) {
      debugPrint('Error inicializando SyncService: $e');
    } finally {
      _isInitialized = true;
      notifyListeners();
    }
  }

  Future<File> _getConfigFile() async {
    if (_configFile != null) return _configFile!;
    final dir = await getApplicationSupportDirectory();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _configFile = File(p.join(dir.path, 'sync_config.json'));
    return _configFile!;
  }

  Future<void> _loadConfig() async {
    final file = await _getConfigFile();
    if (file.existsSync() && file.lengthSync() > 2) {
      try {
        final raw = await file.readAsString();
        final data = jsonDecode(raw) as JsonMap;
        _deviceId = (data['deviceId'] ?? '').toString();
        _deviceName = (data['deviceName'] ?? '').toString();
        _discoveryEnabled = data['discoveryEnabled'] != false;
        _notifyOnAutoSync = data['notifyOnAutoSync'] != false;
        _pairedDevices.clear();
        final list = data['pairedDevices'];
        if (list is List) {
          for (final item in list) {
            if (item is JsonMap) {
              final dev = PairedDevice.fromJson(item);
              if (dev.deviceId.isNotEmpty && dev.authToken.isNotEmpty) {
                _pairedDevices.add(dev);
              }
            }
          }
        }
      } catch (e) {
        debugPrint('Error leyendo sync_config.json: $e');
      }
    }

    bool needsSave = false;
    if (_deviceId.isEmpty) {
      _deviceId = _uuid.v4();
      needsSave = true;
    }
    if (_deviceName.trim().isEmpty) {
      _deviceName = _defaultDeviceName();
      needsSave = true;
    }
    if (needsSave) {
      await _saveConfig();
    }
  }

  String _defaultDeviceName() {
    if (Platform.isAndroid) return 'Móvil Android';
    try {
      final host = Platform.localHostname.trim();
      if (host.isNotEmpty) return host;
    } catch (_) {}
    if (Platform.isWindows) return 'PC Windows';
    if (Platform.isMacOS) return 'Mac';
    return 'PC Linux';
  }

  Future<void> _saveConfig() async {
    try {
      final file = await _getConfigFile();
      final payload = jsonEncode({
        'deviceId': _deviceId,
        'deviceName': _deviceName,
        'discoveryEnabled': _discoveryEnabled,
        'notifyOnAutoSync': _notifyOnAutoSync,
        'pairedDevices': _pairedDevices.map((d) => d.toJson()).toList(),
      });
      await file.writeAsString(payload, flush: true);
    } catch (e) {
      debugPrint('Error guardando sync_config.json: $e');
    }
  }

  Future<String?> refreshLocalIp() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLinkLocal: false,
      );

      String? fallback;
      for (final iface in interfaces) {
        final lowerName = iface.name.toLowerCase();
        final isVirtual = lowerName.contains('vethernet') ||
            lowerName.contains('vmware') ||
            lowerName.contains('virtualbox') ||
            lowerName.contains('vbox') ||
            lowerName.contains('docker') ||
            lowerName.contains('wsl') ||
            lowerName.contains('tailscale');

        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (ip.startsWith('127.') || ip.startsWith('169.254.')) continue;
          if (!isVirtual &&
              (ip.startsWith('192.168.') ||
                  ip.startsWith('10.') ||
                  ip.startsWith('172.'))) {
            _localIp = ip;
            notifyListeners();
            return _localIp;
          }
          fallback ??= ip;
        }
      }
      _localIp = fallback;
      notifyListeners();
      return _localIp;
    } catch (e) {
      debugPrint('Error detectando IP local: $e');
      return _localIp;
    }
  }

  Future<void> setDeviceName(String newName) async {
    final clean = newName.trim();
    if (clean.isEmpty || clean == _deviceName) return;
    _deviceName = clean;
    await _saveConfig();
    notifyListeners();
  }

  Future<void> setDiscoveryEnabled(bool enabled) async {
    if (_discoveryEnabled == enabled) return;
    _discoveryEnabled = enabled;
    await _saveConfig();
    if (enabled) {
      await startLocalNetworkServices();
    } else {
      await stopLocalNetworkServices();
    }
    notifyListeners();
  }

  Future<void> setNotifyOnAutoSync(bool enabled) async {
    if (_notifyOnAutoSync == enabled) return;
    _notifyOnAutoSync = enabled;
    await _saveConfig();
    notifyListeners();
  }

  Future<void> updatePairedDevice(PairedDevice updated) async {
    final idx = _pairedDevices.indexWhere((d) => d.deviceId == updated.deviceId);
    if (idx == -1) {
      _pairedDevices.add(updated);
    } else {
      _pairedDevices[idx] = updated;
    }
    await _saveConfig();
    notifyListeners();
  }

  Future<void> removePairedDevice(
    String deviceId, {
    bool notifyRemote = true,
  }) async {
    final target = _findPairedDevice(deviceId);
    if (target == null) return;

    if (notifyRemote) {
      final online = _onlinePeers[deviceId];
      final ip = online?.ip ?? target.lastIp;
      final port = online?.port ?? target.lastPort;
      if (ip != null && port != null && port > 0) {
        try {
          await http
              .post(
                Uri.http('$ip:$port', '/api/unpair'),
                headers: {'x-sync-token': target.authToken},
              )
              .timeout(const Duration(seconds: 3));
        } catch (_) {}
      }
    }

    _pairedDevices.removeWhere((d) => d.deviceId == deviceId);
    _lastAutoSyncAttempt.remove(deviceId);
    _verifiedPeerSessions.remove(deviceId);
    await _saveConfig();
    notifyListeners();
  }

  // ==================== SERVIDOR HTTP + DESCUBRIMIENTO UDP ====================

  Future<void> startLocalNetworkServices() async {
    await refreshLocalIp();
    await _ensureHttpServerStarted();
    await _startUdpDiscovery();
    notifyListeners();
  }

  Future<void> stopLocalNetworkServices() async {
    _broadcastTimer?.cancel();
    _broadcastTimer = null;
    _peerCleanupTimer?.cancel();
    _peerCleanupTimer = null;
    _udpSocket?.close();
    _udpSocket = null;
    _onlinePeers.clear();
    _verifiedPeerSessions.clear();

    await _httpServer?.close(force: true);
    _httpServer = null;
    _httpPort = null;
    notifyListeners();
  }

  Future<void> _ensureHttpServerStarted() async {
    if (_httpServer != null) return;
    try {
      try {
        _httpServer = await HttpServer.bind(
          InternetAddress.anyIPv4,
          _preferredHttpPort,
          shared: true,
        );
      } catch (_) {
        _httpServer = await HttpServer.bind(InternetAddress.anyIPv4, 0);
      }
      _httpPort = _httpServer!.port;
      _httpServer!.listen(
        _handleHttpRequest,
        onError: (Object e) => debugPrint('Error en servidor HTTP Sync: $e'),
      );
    } catch (e) {
      debugPrint('No se pudo iniciar servidor HTTP de sincronización: $e');
    }
  }

  Future<void> _startUdpDiscovery() async {
    if (_udpSocket != null) return;
    try {
      _udpSocket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        _discoveryUdpPort,
        reuseAddress: true,
      );
      _udpSocket!.broadcastEnabled = true;
      _udpSocket!.listen((event) {
        if (event != RawSocketEvent.read) return;
        final datagram = _udpSocket?.receive();
        if (datagram == null) return;
        _onUdpPacketReceived(datagram);
      });

      _sendUdpPresence();
      _broadcastTimer?.cancel();
      _broadcastTimer = Timer.periodic(
        const Duration(seconds: 5),
        (_) => _sendUdpPresence(),
      );

      _peerCleanupTimer?.cancel();
      _peerCleanupTimer = Timer.periodic(
        const Duration(seconds: 6),
        (_) => _cleanupStalePeers(),
      );
    } catch (e) {
      debugPrint('Error iniciando descubrimiento UDP: $e');
    }
  }

  void _sendUdpPresence() {
    final socket = _udpSocket;
    final port = _httpPort;
    if (socket == null || port == null || _deviceId.isEmpty) return;

    final payload = utf8.encode(
      jsonEncode({
        'app': 'mi_musica_sync',
        'v': 1,
        'id': _deviceId,
        'name': _deviceName,
        'platform': currentPlatform,
        'port': port,
      }),
    );

    final targets = <String>{'255.255.255.255'};

    // Broadcast directo de la subred local (ej. 192.168.1.255) para evitar interfaces virtuales en Windows
    final ip = _localIp;
    if (ip != null) {
      final parts = ip.split('.');
      if (parts.length == 4) {
        targets.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
      }
    }

    // Unicast directo a dispositivos ya guardados (funciona incluso si el router filtra broadcasts)
    for (final dev in _pairedDevices) {
      final peerIp = dev.lastIp;
      if (peerIp != null && peerIp.isNotEmpty && peerIp != _localIp) {
        targets.add(peerIp);
      }
    }

    for (final target in targets) {
      try {
        socket.send(payload, InternetAddress(target), _discoveryUdpPort);
      } catch (_) {}
    }
  }

  void _onUdpPacketReceived(Datagram datagram) {
    try {
      final raw = utf8.decode(datagram.data, allowMalformed: true);
      final map = jsonDecode(raw);
      if (map is! JsonMap) return;
      if (map['app'] != 'mi_musica_sync') return;

      final peerId = (map['id'] ?? '').toString();
      final peerPort = (map['port'] as num?)?.toInt() ?? 0;
      if (peerId.isEmpty || peerId == _deviceId || peerPort <= 0) return;

      final peer = OnlinePeer(
        deviceId: peerId,
        name: (map['name'] ?? 'Dispositivo').toString(),
        platform: (map['platform'] ?? 'unknown').toString(),
        ip: datagram.address.address,
        port: peerPort,
        lastSeen: DateTime.now(),
      );

      final wasOnline = _onlinePeers.containsKey(peerId);
      final prevIp = _onlinePeers[peerId]?.ip;
      _onlinePeers[peerId] = peer;

      if (!wasOnline || prevIp != peer.ip) {
        notifyListeners();
      }

      final saved = _findPairedDevice(peerId);
      if (saved != null && _verifiedPeerSessions.add(peerId)) {
        unawaited(_verifyPairedStatus(peer, saved));
      }

      _maybeTriggerAutoSync(peer);
    } catch (_) {}
  }

  Future<void> _verifyPairedStatus(OnlinePeer peer, PairedDevice saved) async {
    try {
      final resp = await http
          .get(
            Uri.http('${peer.ip}:${peer.port}', '/api/auth-check'),
            headers: {'x-sync-token': saved.authToken},
          )
          .timeout(const Duration(seconds: 4));

      if (resp.statusCode == 401 && _isConfirmedUnpairedResponse(resp.body, saved.deviceId)) {
        await removePairedDevice(saved.deviceId, notifyRemote: false);
        if (!_notificationController.isClosed) {
          _notificationController.add('${saved.nickname} se ha desvinculado');
        }
      }
    } catch (_) {
      _verifiedPeerSessions.remove(peer.deviceId);
    }
  }

  bool _isConfirmedUnpairedResponse(String body, String expectedDeviceId) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is! JsonMap) return false;
      return decoded['unpaired'] == true &&
          (decoded['deviceId'] ?? '').toString() == expectedDeviceId;
    } catch (_) {
      return false;
    }
  }

  void _cleanupStalePeers() {
    final now = DateTime.now();
    final staleIds = <String>[];
    _onlinePeers.forEach((id, peer) {
      if (now.difference(peer.lastSeen) > const Duration(seconds: 16)) {
        staleIds.add(id);
      }
    });
    if (staleIds.isNotEmpty) {
      for (final id in staleIds) {
        _onlinePeers.remove(id);
        _verifiedPeerSessions.remove(id);
      }
      notifyListeners();
    }
  }

  void _maybeTriggerAutoSync(OnlinePeer peer) {
    if (_progress.isActive || !_discoveryEnabled) return;

    final saved = _findPairedDevice(peer.deviceId);
    if (saved == null || !saved.autoSync) return;

    final lastAttempt = _lastAutoSyncAttempt[peer.deviceId];
    if (lastAttempt != null &&
        DateTime.now().difference(lastAttempt) < _autoSyncCooldown) {
      return;
    }

    _lastAutoSyncAttempt[peer.deviceId] = DateTime.now();

    final bool iAmInitiator = _deviceId.compareTo(peer.deviceId) < 0;
    final delay = iAmInitiator ? const Duration(seconds: 1) : const Duration(seconds: 8);

    Timer(delay, () {
      if (_progress.isActive) return;
      final currentPeer = _onlinePeers[peer.deviceId];
      if (currentPeer == null) return;
      final freshSaved = _findPairedDevice(peer.deviceId);
      if (freshSaved == null || !freshSaved.autoSync) return;
      if (freshSaved.lastSyncedAt != null &&
          DateTime.now().difference(freshSaved.lastSyncedAt!) < const Duration(seconds: 25)) {
        return;
      }

      unawaited(syncWithPairedDevice(freshSaved, isAutomatic: true));
    });
  }

  // ==================== EMPAREJAMIENTO QR / PIN ====================

  Future<PairingInfo?> startPairingSession() async {
    await refreshLocalIp();
    await _ensureHttpServerStarted();
    if (_localIp == null || _httpPort == null) return null;

    final rnd = Random.secure();
    final pin = List.generate(6, (_) => rnd.nextInt(10)).join();
    _activePairingPin = pin;
    _pairingPinExpiresAt = DateTime.now().add(const Duration(minutes: 5));
    _sendUdpPresence();
    notifyListeners();

    return PairingInfo(
      deviceId: _deviceId,
      name: _deviceName,
      platform: currentPlatform,
      ip: _localIp!,
      port: _httpPort!,
      pin: pin,
    );
  }

  void stopPairingSession() {
    _activePairingPin = null;
    _pairingPinExpiresAt = null;
  }

  bool _isValidPairingPin(String? pin) {
    if (pin == null || _activePairingPin == null || _pairingPinExpiresAt == null) {
      return false;
    }
    if (DateTime.now().isAfter(_pairingPinExpiresAt!)) {
      stopPairingSession();
      return false;
    }
    return pin.trim() == _activePairingPin;
  }

  PairedDevice? _authenticateToken(String? token) {
    if (token == null || token.isEmpty) return null;
    for (final dev in _pairedDevices) {
      if (dev.authToken == token) return dev;
    }
    return null;
  }

  Future<PairedDevice> pairWithHost({
    required String ip,
    required int port,
    required String pin,
    String? customNickname,
    SyncDirection direction = SyncDirection.bidirectional,
    SyncAudioMode audioMode = SyncAudioMode.wifiFull,
    bool autoSync = false,
  }) async {
    final uri = Uri.http('$ip:$port', '/api/pair');
    final resp = await http
        .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'pin': pin.trim(),
            'deviceId': _deviceId,
            'name': _deviceName,
            'platform': currentPlatform,
            'port': _httpPort ?? 0,
          }),
        )
        .timeout(const Duration(seconds: 10));

    if (resp.statusCode != 200) {
      final msg = resp.statusCode == 401
          ? 'Código incorrecto o caducado'
          : 'Error del anfitrión (${resp.statusCode})';
      throw Exception(msg);
    }

    final data = jsonDecode(resp.body) as JsonMap;
    final hostId = (data['deviceId'] ?? '').toString();
    final hostName = (data['name'] ?? 'Dispositivo').toString();
    final hostPlatform = (data['platform'] ?? 'unknown').toString();
    final token = (data['authToken'] ?? '').toString();

    if (hostId.isEmpty || token.isEmpty) {
      throw Exception('Respuesta de emparejamiento inválida');
    }

    final paired = PairedDevice(
      deviceId: hostId,
      nickname: (customNickname != null && customNickname.trim().isNotEmpty)
          ? customNickname.trim()
          : hostName,
      platform: hostPlatform,
      authToken: token,
      autoSync: autoSync,
      direction: direction,
      audioMode: audioMode,
      lastIp: ip,
      lastPort: port,
    );

    _verifiedPeerSessions.add(hostId);
    await updatePairedDevice(paired);
    return paired;
  }

  // ==================== RUTAS DEL SERVIDOR HTTP ====================

  Future<void> _handleHttpRequest(HttpRequest request) async {
    final path = request.uri.path;
    final method = request.method;

    try {
      if (method == 'GET' && path == '/api/ping') {
        await _sendJson(request.response, HttpStatus.ok, {'ok': true});
        return;
      }

      if (method == 'POST' && path == '/api/pair') {
        await _handlePairRequest(request);
        return;
      }

      final token = request.headers.value('x-sync-token');
      final peer = _authenticateToken(token);
      if (peer == null) {
        await _sendJson(
          request.response,
          HttpStatus.unauthorized,
          {
            'error': 'Token no autorizado',
            'unpaired': true,
            'deviceId': _deviceId,
          },
        );
        return;
      }

      if (method == 'GET' && path == '/api/auth-check') {
        await _sendJson(request.response, HttpStatus.ok, {
          'ok': true,
          'deviceId': _deviceId,
        });
        return;
      }

      if (method == 'POST' && path == '/api/unpair') {
        final peerName = peer.nickname;
        await removePairedDevice(peer.deviceId, notifyRemote: false);
        if (!_notificationController.isClosed) {
          _notificationController.add('$peerName se ha desvinculado');
        }
        await _sendJson(request.response, HttpStatus.ok, {'ok': true});
        return;
      }

      if (method == 'GET' && path == '/api/info') {
        final songs = await _db.getAllSongsOnce();
        final playlists = await _db.getAllPlaylistsOnce();
        final folders = await _db.getAllFoldersOnce();
        final localCount =
            songs.where((s) => s.status == 'LOCAL' && s.localFilePath != null).length;
        await _sendJson(request.response, HttpStatus.ok, {
          'deviceId': _deviceId,
          'name': _deviceName,
          'platform': currentPlatform,
          'songs': songs.length,
          'localSongs': localCount,
          'playlists': playlists.length,
          'folders': folders.length,
        });
        return;
      }

      if (method == 'GET' && path == '/api/snapshot') {
        final snapshot = await _exportSnapshot();
        await _sendJson(request.response, HttpStatus.ok, snapshot);
        return;
      }

      if (method == 'POST' && path == '/api/snapshot') {
        final bodyStr = await utf8.decoder.bind(request).join();
        final payload = jsonDecode(bodyStr) as JsonMap;
        final modeName = payload['audioMode']?.toString();
        final audioMode = SyncAudioMode.values.firstWhere(
          (m) => m.name == modeName,
          orElse: () => peer.audioMode,
        );
        final snapshot = (payload['snapshot'] as JsonMap?) ?? payload;
        final merged = await _importSnapshot(snapshot, audioMode: audioMode);

        await updatePairedDevice(
          peer.copyWith(
            lastSyncedAt: DateTime.now(),
            lastSummary: SyncResult(
              foldersAdded: merged.foldersAdded,
              playlistsAdded: merged.playlistsAdded,
              songsAdded: merged.songsAdded,
              lyricsAdded: merged.lyricsAdded,
            ).buildShortSummary(),
          ),
        );

        await _sendJson(request.response, HttpStatus.ok, {
          'foldersAdded': merged.foldersAdded,
          'playlistsAdded': merged.playlistsAdded,
          'songsAdded': merged.songsAdded,
          'lyricsAdded': merged.lyricsAdded,
          'neededAudioMap': merged.neededAudioRemoteToLocal,
          'neededCoverMap': merged.neededCoverRemoteToLocal,
        });
        return;
      }

      if (path.startsWith('/api/audio/')) {
        final songId = Uri.decodeComponent(path.substring('/api/audio/'.length));
        if (method == 'GET') {
          await _handleDownloadAudioRequest(request, songId);
          return;
        } else if (method == 'POST') {
          await _handleUploadAudioRequest(request, songId);
          return;
        }
      }

      if (path.startsWith('/api/cover/')) {
        final playlistId = Uri.decodeComponent(path.substring('/api/cover/'.length));
        if (method == 'GET') {
          await _handleDownloadCoverRequest(request, playlistId);
          return;
        } else if (method == 'POST') {
          await _handleUploadCoverRequest(request, playlistId);
          return;
        }
      }

      await _sendJson(request.response, HttpStatus.notFound, {'error': 'Ruta no encontrada'});
    } catch (e) {
      debugPrint('Error atendiendo $method $path: $e');
      try {
        await _sendJson(
          request.response,
          HttpStatus.internalServerError,
          {'error': e.toString()},
        );
      } catch (_) {}
    }
  }

  Future<void> _handlePairRequest(HttpRequest request) async {
    final bodyStr = await utf8.decoder.bind(request).join();
    final data = jsonDecode(bodyStr) as JsonMap;
    final pin = data['pin']?.toString();

    if (!_isValidPairingPin(pin)) {
      await _sendJson(
        request.response,
        HttpStatus.unauthorized,
        {'error': 'Código inválido o caducado'},
      );
      return;
    }

    final clientId = (data['deviceId'] ?? '').toString();
    final clientName = (data['name'] ?? 'Dispositivo').toString();
    final clientPlatform = (data['platform'] ?? 'unknown').toString();
    final clientPort = (data['port'] as num?)?.toInt();

    if (clientId.isEmpty) {
      await _sendJson(request.response, HttpStatus.badRequest, {'error': 'deviceId vacío'});
      return;
    }

    final existing = _findPairedDevice(clientId);
    final token = existing?.authToken ?? '${_uuid.v4()}${_uuid.v4()}'.replaceAll('-', '');

    final savedClient = (existing ??
            PairedDevice(
              deviceId: clientId,
              nickname: clientName,
              platform: clientPlatform,
              authToken: token,
            ))
        .copyWith(
      authToken: token,
      platform: clientPlatform,
      lastIp: request.connectionInfo?.remoteAddress.address,
      lastPort: (clientPort != null && clientPort > 0) ? clientPort : existing?.lastPort,
    );

    _verifiedPeerSessions.add(clientId);
    await updatePairedDevice(savedClient);
    stopPairingSession();

    await _sendJson(request.response, HttpStatus.ok, {
      'deviceId': _deviceId,
      'name': _deviceName,
      'platform': currentPlatform,
      'authToken': token,
    });
  }

  Future<void> _handleDownloadAudioRequest(HttpRequest request, String songId) async {
    final song = await _db.getSongById(songId);
    final path = song?.localFilePath;
    if (song == null || path == null || !File(path).existsSync()) {
      await _sendJson(request.response, HttpStatus.notFound, {'error': 'Audio no disponible'});
      return;
    }

    final file = File(path);
    final ext = p.extension(path).isNotEmpty ? p.extension(path) : '.m4a';
    request.response.statusCode = HttpStatus.ok;
    request.response.headers.set('content-type', 'application/octet-stream');
    request.response.headers.set('x-file-ext', ext);
    request.response.headers.set('content-length', await file.length());
    await request.response.addStream(file.openRead());
    await request.response.close();
  }

  Future<void> _handleUploadAudioRequest(HttpRequest request, String localSongId) async {
    final song = await _db.getSongById(localSongId);
    if (song == null) {
      await _sendJson(request.response, HttpStatus.notFound, {'error': 'Canción no encontrada'});
      return;
    }

    final extHeader = request.headers.value('x-file-ext') ?? '.m4a';
    final safeExt = extHeader.startsWith('.') ? extHeader : '.$extHeader';
    final targetPath = await _buildAudioDestinationPath(song, safeExt);
    final tmpFile = File('$targetPath.sync_tmp');

    final sink = tmpFile.openWrite();
    try {
      await sink.addStream(request);
    } finally {
      await sink.close();
    }

    if (!tmpFile.existsSync() || tmpFile.lengthSync() < 512) {
      try {
        await tmpFile.delete();
      } catch (_) {}
      await _sendJson(request.response, HttpStatus.badRequest, {'error': 'Archivo vacío'});
      return;
    }

    final finalFile = File(targetPath);
    if (finalFile.existsSync()) {
      try {
        await finalFile.delete();
      } catch (_) {}
    }
    await tmpFile.rename(targetPath);

    final digest = await sha256.bind(finalFile.openRead()).first;
    await _db.updateSongDownloadStatus(
      songId: song.id,
      status: 'LOCAL',
      localFilePath: targetPath,
      fileHash: digest.toString(),
    );

    await _sendJson(request.response, HttpStatus.ok, {'ok': true});
  }

  Future<void> _handleDownloadCoverRequest(HttpRequest request, String playlistId) async {
    final pl = await _db.getPlaylistById(playlistId);
    final path = pl?.customCoverPath;
    if (pl == null || path == null || !File(path).existsSync()) {
      await _sendJson(request.response, HttpStatus.notFound, {'error': 'Portada no disponible'});
      return;
    }

    final file = File(path);
    final ext = p.extension(path).isNotEmpty ? p.extension(path) : '.jpg';
    request.response.statusCode = HttpStatus.ok;
    request.response.headers.set('content-type', 'application/octet-stream');
    request.response.headers.set('x-file-ext', ext);
    request.response.headers.set('content-length', await file.length());
    await request.response.addStream(file.openRead());
    await request.response.close();
  }

  Future<void> _handleUploadCoverRequest(HttpRequest request, String localPlaylistId) async {
    final pl = await _db.getPlaylistById(localPlaylistId);
    if (pl == null) {
      await _sendJson(request.response, HttpStatus.notFound, {'error': 'Playlist no encontrada'});
      return;
    }

    final extHeader = request.headers.value('x-file-ext') ?? '.jpg';
    final safeExt = extHeader.startsWith('.') ? extHeader : '.$extHeader';
    final targetPath = await _buildCoverDestinationPath(localPlaylistId, safeExt);
    final file = File(targetPath);

    final sink = file.openWrite();
    try {
      await sink.addStream(request);
    } finally {
      await sink.close();
    }

    await _db.updatePlaylistDetails(
      playlistId: localPlaylistId,
      customCoverPath: targetPath,
    );

    await _sendJson(request.response, HttpStatus.ok, {'ok': true});
  }

  Future<void> _sendJson(
    HttpResponse response,
    int statusCode,
    JsonMap body,
  ) async {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    await response.close();
  }

  // ==================== EXPORTACIÓN Y FUSIÓN DE BASE DE DATOS ====================

  Future<JsonMap> _exportSnapshot() async {
    final folders = await _db.getAllFoldersOnce();
    final playlists = await _db.getAllPlaylistsOnce();
    final songs = await _db.getAllSongsOnce();
    final playlistSongs = await _db.getAllPlaylistSongsOnce();
    final lyrics = await _db.getAllLyricsOnce();

    return {
      'deviceId': _deviceId,
      'exportedAt': DateTime.now().toIso8601String(),
      'folders': folders
          .map((f) => {
                'id': f.id,
                'name': f.name,
                'updatedAt': f.updatedAt.toIso8601String(),
              })
          .toList(),
      'playlists': playlists
          .map((pl) => {
                'id': pl.id,
                'name': pl.name,
                'sourceUrl': pl.sourceUrl,
                'folderId': pl.folderId,
                'hasCustomCover': pl.customCoverPath != null &&
                    pl.customCoverPath!.isNotEmpty &&
                    File(pl.customCoverPath!).existsSync(),
                'updatedAt': pl.updatedAt.toIso8601String(),
              })
          .toList(),
      'songs': songs
          .map((s) => {
                'id': s.id,
                'title': s.title,
                'artist': s.artist,
                'album': s.album,
                'durationSeconds': s.durationSeconds,
                'coverUrl': s.coverUrl,
                'artistImageUrl': s.artistImageUrl,
                'fileHash': s.fileHash,
                'hasLocalAudio': s.status == 'LOCAL' &&
                    s.localFilePath != null &&
                    File(s.localFilePath!).existsSync(),
                'updatedAt': s.updatedAt.toIso8601String(),
              })
          .toList(),
      'playlistSongs': playlistSongs
          .map((ps) => {
                'playlistId': ps.playlistId,
                'songId': ps.songId,
                'position': ps.position,
              })
          .toList(),
      'lyrics': lyrics
          .map((l) => {
                'songId': l.songId,
                'syncedLyrics': l.syncedLyrics,
                'plainLyrics': l.plainLyrics,
                'isInstrumental': l.isInstrumental,
                'offsetMs': l.offsetMs,
                'source': l.source,
                'updatedAt': l.updatedAt.toIso8601String(),
              })
          .toList(),
    };
  }

  Future<_SnapshotMergeOutput> _importSnapshot(
    JsonMap snapshot, {
    required SyncAudioMode audioMode,
  }) async {
    return _db.transaction(() async {
      int foldersAdded = 0;
      int playlistsAdded = 0;
      int songsAdded = 0;
      int lyricsAdded = 0;

      final neededAudio = <String, String>{};
      final neededCovers = <String, String>{};

      // 1. Carpetas
      final localFolders = await _db.getAllFoldersOnce();
      final localFolderById = {for (final f in localFolders) f.id: f};
      final localFolderByName = {for (final f in localFolders) f.name.trim().toLowerCase(): f};
      final remoteFolderMap = <String, String>{};

      final rawFolders = (snapshot['folders'] as List?) ?? const [];
      for (final raw in rawFolders) {
        if (raw is! JsonMap) continue;
        final rId = (raw['id'] ?? '').toString();
        final rName = (raw['name'] ?? '').toString().trim();
        if (rId.isEmpty || rName.isEmpty) continue;
        final rUpdated = DateTime.tryParse((raw['updatedAt'] ?? '').toString()) ?? DateTime.now();

        final existing = localFolderById[rId] ?? localFolderByName[rName.toLowerCase()];
        if (existing == null) {
          await _db.createOrUpdateFolder(
            PlaylistFoldersCompanion.insert(
              id: rId,
              name: rName,
              updatedAt: Value(rUpdated),
            ),
          );
          remoteFolderMap[rId] = rId;
          foldersAdded++;
        } else {
          remoteFolderMap[rId] = existing.id;
          if (rUpdated.isAfter(existing.updatedAt) && existing.name != rName) {
            await _db.renameFolder(existing.id, rName);
          }
        }
      }

      // 2. Playlists
      final localPlaylists = await _db.getAllPlaylistsOnce();
      final localPlaylistById = {for (final pl in localPlaylists) pl.id: pl};
      final localPlaylistsByName = <String, List<Playlist>>{};
      for (final lp in localPlaylists) {
        localPlaylistsByName.putIfAbsent(lp.name.trim().toLowerCase(), () => []).add(lp);
      }
      final remotePlaylistMap = <String, String>{};

      final rawPlaylists = (snapshot['playlists'] as List?) ?? const [];
      for (final raw in rawPlaylists) {
        if (raw is! JsonMap) continue;
        final rId = (raw['id'] ?? '').toString();
        final rName = (raw['name'] ?? '').toString().trim();
        if (rId.isEmpty || rName.isEmpty) continue;
        final rSourceUrl = raw['sourceUrl']?.toString();
        final rFolderId = raw['folderId']?.toString();
        final mappedFolderId = rFolderId != null ? (remoteFolderMap[rFolderId] ?? rFolderId) : null;
        final hasRemoteCover = raw['hasCustomCover'] == true;
        final rUpdated = DateTime.tryParse((raw['updatedAt'] ?? '').toString()) ?? DateTime.now();

        Playlist? existing = localPlaylistById[rId];
        if (existing == null) {
          final candidates = localPlaylistsByName[rName.toLowerCase()] ?? const <Playlist>[];
          for (final lp in candidates) {
            if (rSourceUrl == null || lp.sourceUrl == rSourceUrl) {
              existing = lp;
              break;
            }
          }
        }

        if (existing == null) {
          await _db.createOrUpdatePlaylist(
            PlaylistsCompanion.insert(
              id: rId,
              name: rName,
              sourceUrl: Value(rSourceUrl),
              folderId: Value(mappedFolderId),
              updatedAt: Value(rUpdated),
            ),
          );
          remotePlaylistMap[rId] = rId;
          playlistsAdded++;
          if (hasRemoteCover) {
            neededCovers[rId] = rId;
          }
        } else {
          remotePlaylistMap[rId] = existing.id;
          if (rUpdated.isAfter(existing.updatedAt)) {
            await _db.updatePlaylistDetails(playlistId: existing.id, name: rName);
            if (mappedFolderId != null && existing.folderId == null) {
              await _db.movePlaylistToFolder(existing.id, mappedFolderId);
            }
          }
          final hasLocalCover = existing.customCoverPath != null &&
              existing.customCoverPath!.isNotEmpty &&
              File(existing.customCoverPath!).existsSync();
          if (hasRemoteCover && !hasLocalCover) {
            neededCovers[rId] = existing.id;
          }
        }
      }

      // 3. Canciones (pre-indexadas por título normalizado para evitar bucle O(N*M) lento en móvil)
      final localSongs = await _db.getAllSongsOnce();
      final localSongById = {for (final s in localSongs) s.id: s};
      final localSongByHash = {
        for (final s in localSongs)
          if (s.fileHash != null && s.fileHash!.isNotEmpty) s.fileHash!: s,
      };
      final localSongsByNormTitle = <String, List<Song>>{};
      for (final ls in localSongs) {
        final norm = AppDatabase.normalizeMusicText(ls.title, isTitle: true);
        if (norm.isNotEmpty) {
          localSongsByNormTitle.putIfAbsent(norm, () => []).add(ls);
        }
      }
      final remoteSongMap = <String, String>{};

      final rawSongs = (snapshot['songs'] as List?) ?? const [];
      for (final raw in rawSongs) {
        if (raw is! JsonMap) continue;
        final rId = (raw['id'] ?? '').toString();
        final rTitle = (raw['title'] ?? '').toString().trim();
        final rArtist = (raw['artist'] ?? '').toString().trim();
        if (rId.isEmpty || rTitle.isEmpty) continue;

        final rAlbum = (raw['album'] ?? 'Desconocido').toString();
        final rDuration = (raw['durationSeconds'] as num?)?.toInt() ?? 0;
        final rCoverUrl = raw['coverUrl']?.toString();
        final rArtistImg = raw['artistImageUrl']?.toString();
        final rHash = raw['fileHash']?.toString();
        final hasRemoteAudio = raw['hasLocalAudio'] == true;
        final rUpdated = DateTime.tryParse((raw['updatedAt'] ?? '').toString()) ?? DateTime.now();

        Song? existing = localSongById[rId];
        if (existing == null && rHash != null && rHash.isNotEmpty) {
          existing = localSongByHash[rHash];
        }
        if (existing == null) {
          final normRemote = AppDatabase.normalizeMusicText(rTitle, isTitle: true);
          final candidates = localSongsByNormTitle[normRemote] ?? const <Song>[];
          for (final ls in candidates) {
            if (AppDatabase.tracksMatch(
              titleA: rTitle,
              artistA: rArtist,
              albumA: rAlbum,
              durationA: rDuration,
              titleB: ls.title,
              artistB: ls.artist,
              albumB: ls.album,
              durationB: ls.durationSeconds,
              requireAlbumMatchIfKnown: true,
            )) {
              existing = ls;
              break;
            }
          }
        }

        if (existing == null) {
          await _db.upsertSong(
            SongsCompanion.insert(
              id: rId,
              title: rTitle,
              artist: rArtist.isEmpty ? 'Desconocido' : rArtist,
              album: Value(rAlbum),
              durationSeconds: Value(rDuration),
              coverUrl: Value(rCoverUrl),
              artistImageUrl: Value(rArtistImg),
              status: const Value('CLOUD_ONLY'),
              updatedAt: Value(rUpdated),
            ),
          );
          remoteSongMap[rId] = rId;
          songsAdded++;
          if (hasRemoteAudio && audioMode == SyncAudioMode.wifiFull) {
            neededAudio[rId] = rId;
          }
        } else {
          remoteSongMap[rId] = existing.id;
          final needsAlbum = !AppDatabase.isKnownAlbum(existing.album) &&
              AppDatabase.isKnownAlbum(rAlbum);
          final needsCover = (existing.coverUrl == null || existing.coverUrl!.isEmpty) &&
              rCoverUrl != null &&
              rCoverUrl.isNotEmpty;
          final needsArtistImg =
              (existing.artistImageUrl == null || existing.artistImageUrl!.isEmpty) &&
                  rArtistImg != null &&
                  rArtistImg.isNotEmpty;

          if (needsAlbum || needsCover || needsArtistImg) {
            await _db.updateSongMetadata(
              songId: existing.id,
              album: needsAlbum ? rAlbum : null,
              coverUrl: needsCover ? rCoverUrl : null,
              artistImageUrl: needsArtistImg ? rArtistImg : null,
            );
          }

          final hasLocalAudio = existing.status == 'LOCAL' &&
              existing.localFilePath != null &&
              File(existing.localFilePath!).existsSync();
          if (!hasLocalAudio && hasRemoteAudio && audioMode == SyncAudioMode.wifiFull) {
            neededAudio[rId] = existing.id;
          }
        }
      }

      // 4. Relaciones Playlist <-> Canción (aditivo sin borrar canciones locales)
      final localRels = await _db.getAllPlaylistSongsOnce();
      final existingRelKeys = localRels.map((r) => '${r.playlistId}|${r.songId}').toSet();
      final maxPosByPlaylist = <String, int>{};
      for (final r in localRels) {
        final cur = maxPosByPlaylist[r.playlistId] ?? -1;
        if (r.position > cur) maxPosByPlaylist[r.playlistId] = r.position;
      }

      final rawRels = (snapshot['playlistSongs'] as List?) ?? const [];
      for (final raw in rawRels) {
        if (raw is! JsonMap) continue;
        final rPlId = (raw['playlistId'] ?? '').toString();
        final rSongId = (raw['songId'] ?? '').toString();
        final localPlId = remotePlaylistMap[rPlId];
        final localSongId = remoteSongMap[rSongId];
        if (localPlId == null || localSongId == null) continue;

        final key = '$localPlId|$localSongId';
        if (existingRelKeys.add(key)) {
          final nextPos = (maxPosByPlaylist[localPlId] ?? -1) + 1;
          maxPosByPlaylist[localPlId] = nextPos;
          await _db.upsertPlaylistSongPosition(
            playlistId: localPlId,
            songId: localSongId,
            position: nextPos,
          );
        }
      }

      // 5. Letras
      final localLyrics = await _db.getAllLyricsOnce();
      final localLyricBySong = {for (final l in localLyrics) l.songId: l};
      final rawLyrics = (snapshot['lyrics'] as List?) ?? const [];
      for (final raw in rawLyrics) {
        if (raw is! JsonMap) continue;
        final rSongId = (raw['songId'] ?? '').toString();
        final localSongId = remoteSongMap[rSongId];
        if (localSongId == null) continue;

        final rUpdated = DateTime.tryParse((raw['updatedAt'] ?? '').toString()) ?? DateTime.now();
        final existing = localLyricBySong[localSongId];
        if (existing == null || rUpdated.isAfter(existing.updatedAt)) {
          await _db.saveLyrics(
            SongLyricsCompanion.insert(
              songId: localSongId,
              syncedLyrics: Value(raw['syncedLyrics']?.toString()),
              plainLyrics: Value(raw['plainLyrics']?.toString()),
              isInstrumental: Value(raw['isInstrumental'] == true),
              offsetMs: Value((raw['offsetMs'] as num?)?.toInt() ?? 0),
              source: Value((raw['source'] ?? 'lrclib').toString()),
              updatedAt: Value(rUpdated),
            ),
          );
          if (existing == null) lyricsAdded++;
        }
      }

      return _SnapshotMergeOutput(
        foldersAdded: foldersAdded,
        playlistsAdded: playlistsAdded,
        songsAdded: songsAdded,
        lyricsAdded: lyricsAdded,
        neededAudioRemoteToLocal: neededAudio,
        neededCoverRemoteToLocal: neededCovers,
      );
    });
  }

  // ==================== MOTOR DE SINCRONIZACIÓN CLIENTE ====================

  void cancelActiveSync() {
    if (_progress.isActive) {
      _cancelRequested = true;
      _updateProgress(_progress.copyWith(statusMessage: 'Cancelando...'));
    }
  }

  void _updateProgress(SyncProgress next) {
    _progress = next;
    notifyListeners();
  }

  Future<SyncResult> syncWithPairedDevice(
    PairedDevice device, {
    SyncDirection? directionOverride,
    SyncAudioMode? audioModeOverride,
    bool isAutomatic = false,
  }) async {
    if (_progress.isActive) {
      throw Exception('Ya hay una sincronización en curso');
    }

    final peer = _onlinePeers[device.deviceId];
    final ip = peer?.ip ?? device.lastIp;
    final port = peer?.port ?? device.lastPort;
    if (ip == null || port == null || port <= 0) {
      throw Exception(
        'Dispositivo sin dirección IP conocida. Abre la app en ambos dispositivos en el mismo Wi-Fi.',
      );
    }

    final direction = directionOverride ?? device.direction;
    final audioMode = audioModeOverride ?? device.audioMode;
    final headers = {'x-sync-token': device.authToken};

    _cancelRequested = false;
    _updateProgress(
      SyncProgress(
        isActive: true,
        peerDeviceId: device.deviceId,
        statusMessage: 'Conectando con ${device.nickname}...',
      ),
    );

    int foldersAdded = 0;
    int playlistsAdded = 0;
    int songsAdded = 0;
    int lyricsAdded = 0;
    int audioDownloaded = 0;
    int audioUploaded = 0;
    int coversSynced = 0;
    int totalBytes = 0;

    try {
      final infoResp = await http
          .get(Uri.http('$ip:$port', '/api/info'), headers: headers)
          .timeout(const Duration(seconds: 8));
      if (infoResp.statusCode == 401) {
        if (_isConfirmedUnpairedResponse(infoResp.body, device.deviceId)) {
          await removePairedDevice(device.deviceId, notifyRemote: false);
        }
        throw Exception(
          '${device.nickname} fue desvinculado en el otro dispositivo.',
        );
      }
      if (infoResp.statusCode != 200) {
        throw Exception('No se pudo conectar (${infoResp.statusCode})');
      }

      // 1. RECIBIR (Anfitrión -> Este dispositivo)
      if (direction == SyncDirection.bidirectional ||
          direction == SyncDirection.receiveOnly) {
        if (_cancelRequested) throw Exception('Sincronización cancelada');

        _updateProgress(
          SyncProgress(
            isActive: true,
            peerDeviceId: device.deviceId,
            statusMessage: 'Descargando biblioteca de ${device.nickname}...',
          ),
        );

        final snapResp = await http
            .get(Uri.http('$ip:$port', '/api/snapshot'), headers: headers)
            .timeout(const Duration(seconds: 90));
        if (snapResp.statusCode != 200) {
          throw Exception('Error descargando snapshot (${snapResp.statusCode})');
        }

        final remoteSnap = jsonDecode(snapResp.body) as JsonMap;
        final merged = await _importSnapshot(remoteSnap, audioMode: audioMode);
        foldersAdded += merged.foldersAdded;
        playlistsAdded += merged.playlistsAdded;
        songsAdded += merged.songsAdded;
        lyricsAdded += merged.lyricsAdded;

        for (final entry in merged.neededCoverRemoteToLocal.entries) {
          if (_cancelRequested) break;
          final bytes = await _downloadCoverFromHost(
            ip: ip,
            port: port,
            headers: headers,
            remotePlaylistId: entry.key,
            localPlaylistId: entry.value,
          );
          if (bytes > 0) {
            coversSynced++;
            totalBytes += bytes;
          }
        }

        final audioEntries = merged.neededAudioRemoteToLocal.entries.toList();
        for (int i = 0; i < audioEntries.length; i++) {
          if (_cancelRequested) break;
          final entry = audioEntries[i];
          _updateProgress(
            SyncProgress(
              isActive: true,
              peerDeviceId: device.deviceId,
              statusMessage:
                  'Recibiendo audio ${i + 1}/${audioEntries.length} (${_formatBytes(totalBytes)})',
              currentStep: i + 1,
              totalSteps: audioEntries.length,
              transferredBytes: totalBytes,
            ),
          );
          final bytes = await _downloadAudioFromHost(
            ip: ip,
            port: port,
            headers: headers,
            remoteSongId: entry.key,
            localSongId: entry.value,
          );
          if (bytes > 0) {
            audioDownloaded++;
            totalBytes += bytes;
          }
        }
      }

      // 2. ENVIAR (Este dispositivo -> Anfitrión)
      if (!_cancelRequested &&
          (direction == SyncDirection.bidirectional ||
              direction == SyncDirection.sendOnly)) {
        _updateProgress(
          SyncProgress(
            isActive: true,
            peerDeviceId: device.deviceId,
            statusMessage: 'Enviando biblioteca a ${device.nickname}...',
            transferredBytes: totalBytes,
          ),
        );

        final localSnap = await _exportSnapshot();
        final postResp = await http
            .post(
              Uri.http('$ip:$port', '/api/snapshot'),
              headers: {
                ...headers,
                'Content-Type': 'application/json',
              },
              body: jsonEncode({
                'audioMode': audioMode.name,
                'snapshot': localSnap,
              }),
            )
            .timeout(const Duration(seconds: 120));

        if (postResp.statusCode != 200) {
          throw Exception('Error enviando snapshot (${postResp.statusCode})');
        }

        final hostReply = jsonDecode(postResp.body) as JsonMap;
        final neededCoverMap =
            (hostReply['neededCoverMap'] as Map?)?.cast<String, dynamic>() ?? const {};
        final neededAudioMap =
            (hostReply['neededAudioMap'] as Map?)?.cast<String, dynamic>() ?? const {};

        for (final entry in neededCoverMap.entries) {
          if (_cancelRequested) break;
          final bytes = await _uploadCoverToHost(
            ip: ip,
            port: port,
            headers: headers,
            localPlaylistId: entry.key,
            remotePlaylistId: entry.value.toString(),
          );
          if (bytes > 0) {
            coversSynced++;
            totalBytes += bytes;
          }
        }

        final uploadEntries = neededAudioMap.entries.toList();
        for (int i = 0; i < uploadEntries.length; i++) {
          if (_cancelRequested) break;
          final entry = uploadEntries[i];
          _updateProgress(
            SyncProgress(
              isActive: true,
              peerDeviceId: device.deviceId,
              statusMessage:
                  'Enviando audio ${i + 1}/${uploadEntries.length} (${_formatBytes(totalBytes)})',
              currentStep: i + 1,
              totalSteps: uploadEntries.length,
              transferredBytes: totalBytes,
            ),
          );
          final bytes = await _uploadAudioToHost(
            ip: ip,
            port: port,
            headers: headers,
            localSongId: entry.key,
            remoteSongId: entry.value.toString(),
          );
          if (bytes > 0) {
            audioUploaded++;
            totalBytes += bytes;
          }
        }
      }

      final result = SyncResult(
        foldersAdded: foldersAdded,
        playlistsAdded: playlistsAdded,
        songsAdded: songsAdded,
        lyricsAdded: lyricsAdded,
        audioDownloaded: audioDownloaded,
        audioUploaded: audioUploaded,
        coversSynced: coversSynced,
      );

      final summary = result.buildShortSummary();
      await updatePairedDevice(
        device.copyWith(
          lastIp: ip,
          lastPort: port,
          lastSyncedAt: DateTime.now(),
          lastSummary: summary,
        ),
      );

      if (isAutomatic && _notifyOnAutoSync && !_notificationController.isClosed) {
        _notificationController.add('Sincronizado con ${device.nickname}: $summary');
      }

      return result;
    } finally {
      _cancelRequested = false;
      _updateProgress(const SyncProgress());
    }
  }

  Future<int> _downloadAudioFromHost({
    required String ip,
    required int port,
    required Map<String, String> headers,
    required String remoteSongId,
    required String localSongId,
  }) async {
    final song = await _db.getSongById(localSongId);
    if (song == null) return 0;

    final client = HttpClient();
    try {
      final req = await client
          .getUrl(Uri.http('$ip:$port', '/api/audio/${Uri.encodeComponent(remoteSongId)}'))
          .timeout(const Duration(seconds: 12));
      headers.forEach((k, v) => req.headers.set(k, v));
      final resp = await req.close().timeout(const Duration(seconds: 20));
      if (resp.statusCode != HttpStatus.ok) return 0;

      final extHeader = resp.headers.value('x-file-ext') ?? '.m4a';
      final safeExt = extHeader.startsWith('.') ? extHeader : '.$extHeader';
      final targetPath = await _buildAudioDestinationPath(song, safeExt);
      final tmpFile = File('$targetPath.sync_tmp');

      int byteCount = 0;
      final sink = tmpFile.openWrite();
      try {
        await for (final chunk in resp) {
          byteCount += chunk.length;
          sink.add(chunk);
        }
      } finally {
        await sink.close();
      }

      if (byteCount < 512) {
        try {
          await tmpFile.delete();
        } catch (_) {}
        return 0;
      }

      final finalFile = File(targetPath);
      if (finalFile.existsSync()) {
        try {
          await finalFile.delete();
        } catch (_) {}
      }
      await tmpFile.rename(targetPath);

      final digest = await sha256.bind(finalFile.openRead()).first;
      await _db.updateSongDownloadStatus(
        songId: song.id,
        status: 'LOCAL',
        localFilePath: targetPath,
        fileHash: digest.toString(),
      );
      return byteCount;
    } catch (e) {
      debugPrint('Error descargando audio $remoteSongId: $e');
      return 0;
    } finally {
      client.close(force: true);
    }
  }

  Future<int> _uploadAudioToHost({
    required String ip,
    required int port,
    required Map<String, String> headers,
    required String localSongId,
    required String remoteSongId,
  }) async {
    final song = await _db.getSongById(localSongId);
    final path = song?.localFilePath;
    if (song == null || path == null || !File(path).existsSync()) return 0;

    final file = File(path);
    final fileSize = await file.length();
    final ext = p.extension(path).isNotEmpty ? p.extension(path) : '.m4a';

    final client = HttpClient();
    try {
      final req = await client
          .postUrl(Uri.http('$ip:$port', '/api/audio/${Uri.encodeComponent(remoteSongId)}'))
          .timeout(const Duration(seconds: 12));
      headers.forEach((k, v) => req.headers.set(k, v));
      req.headers.set('content-type', 'application/octet-stream');
      req.headers.set('x-file-ext', ext);
      req.headers.set('content-length', fileSize);
      await req.addStream(file.openRead());
      final resp = await req.close().timeout(const Duration(seconds: 30));
      await resp.drain<void>();
      return resp.statusCode == HttpStatus.ok ? fileSize : 0;
    } catch (e) {
      debugPrint('Error subiendo audio $localSongId: $e');
      return 0;
    } finally {
      client.close(force: true);
    }
  }

  Future<int> _downloadCoverFromHost({
    required String ip,
    required int port,
    required Map<String, String> headers,
    required String remotePlaylistId,
    required String localPlaylistId,
  }) async {
    final client = HttpClient();
    try {
      final req = await client
          .getUrl(Uri.http('$ip:$port', '/api/cover/${Uri.encodeComponent(remotePlaylistId)}'))
          .timeout(const Duration(seconds: 10));
      headers.forEach((k, v) => req.headers.set(k, v));
      final resp = await req.close().timeout(const Duration(seconds: 15));
      if (resp.statusCode != HttpStatus.ok) return 0;

      final extHeader = resp.headers.value('x-file-ext') ?? '.jpg';
      final safeExt = extHeader.startsWith('.') ? extHeader : '.$extHeader';
      final targetPath = await _buildCoverDestinationPath(localPlaylistId, safeExt);
      final file = File(targetPath);

      int byteCount = 0;
      final sink = file.openWrite();
      try {
        await for (final chunk in resp) {
          byteCount += chunk.length;
          sink.add(chunk);
        }
      } finally {
        await sink.close();
      }

      if (byteCount > 0) {
        await _db.updatePlaylistDetails(
          playlistId: localPlaylistId,
          customCoverPath: targetPath,
        );
      }
      return byteCount;
    } catch (_) {
      return 0;
    } finally {
      client.close(force: true);
    }
  }

  Future<int> _uploadCoverToHost({
    required String ip,
    required int port,
    required Map<String, String> headers,
    required String localPlaylistId,
    required String remotePlaylistId,
  }) async {
    final pl = await _db.getPlaylistById(localPlaylistId);
    final path = pl?.customCoverPath;
    if (pl == null || path == null || !File(path).existsSync()) return 0;

    final file = File(path);
    final fileSize = await file.length();
    final ext = p.extension(path).isNotEmpty ? p.extension(path) : '.jpg';

    final client = HttpClient();
    try {
      final req = await client
          .postUrl(Uri.http('$ip:$port', '/api/cover/${Uri.encodeComponent(remotePlaylistId)}'))
          .timeout(const Duration(seconds: 10));
      headers.forEach((k, v) => req.headers.set(k, v));
      req.headers.set('content-type', 'application/octet-stream');
      req.headers.set('x-file-ext', ext);
      req.headers.set('content-length', fileSize);
      await req.addStream(file.openRead());
      final resp = await req.close().timeout(const Duration(seconds: 15));
      await resp.drain<void>();
      return resp.statusCode == HttpStatus.ok ? fileSize : 0;
    } catch (_) {
      return 0;
    } finally {
      client.close(force: true);
    }
  }

  Future<String> _buildAudioDestinationPath(Song song, String ext) async {
    final baseDir = await _settings.resolveDownloadDirectory();
    if (!await baseDir.exists()) {
      await baseDir.create(recursive: true);
    }

    final safeName = '${song.artist} - ${song.title}'
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .trim();
    final trimmed = safeName.length > 70 ? safeName.substring(0, 70) : safeName;
    return p.join(
      baseDir.path,
      '${trimmed}_${song.id.substring(0, min(8, song.id.length))}$ext',
    );
  }

  Future<String> _buildCoverDestinationPath(String playlistId, String ext) async {
    final support = await getApplicationSupportDirectory();
    final coversDir = Directory(p.join(support.path, 'playlist_covers'));
    if (!await coversDir.exists()) {
      await coversDir.create(recursive: true);
    }
    return p.join(
      coversDir.path,
      '${playlistId}_${DateTime.now().millisecondsSinceEpoch}$ext',
    );
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  void dispose() {
    unawaited(stopLocalNetworkServices());
    _notificationController.close();
    super.dispose();
  }
}