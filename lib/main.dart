import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:cryptography/cryptography.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'router_3d_model.dart';

// Must match folderKey in OpenWrt Go daemon (32 bytes)
const String sharedAesKey = 'MyVpnSecretKey2026JamaicaOpenWrt';

// Hardcoded at compile time from GitHub Secret DEV_PIN
const String compiledDevPin = String.fromEnvironment('DEV_PIN', defaultValue: '');

const String routerHost = '192.168.8.1';
const int routerPort = 8080;

String routerUrl(String path) => 'http://$routerHost:$routerPort$path';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const FiWiWifiApp());
}

class FiWiWifiApp extends StatelessWidget {
  const FiWiWifiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'FiWi Wi-Fi',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF00E5A8),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF0A0F14),
        cardColor: const Color(0xFF121A24),
      ),
      home: const AnimatedSplashScreen(),
    );
  }
}

class ServerProfile {
  String name;
  String proxyHost;
  int proxyPort;
  String connectionMethod;
  bool useTls;
  String sni;
  String payload;
  String sshHost;
  int sshPort;
  String sshUser;
  String sshPass;

  ServerProfile({
    required this.name,
    required this.proxyHost,
    required this.proxyPort,
    this.connectionMethod = 'http_upgrade',
    this.useTls = false,
    this.sni = '',
    required this.payload,
    required this.sshHost,
    required this.sshPort,
    required this.sshUser,
    required this.sshPass,
  });

  factory ServerProfile.fromJson(Map<String, dynamic> json) {
    final legacyUseTls = json['use_tls'] == true;
    final method = json['connection_method']?.toString() ??
        (legacyUseTls ? 'tls_http_upgrade' : 'http_upgrade');

    int port(String key, int fallback) {
      final value = json[key];
      final parsed = value == null
          ? fallback
          : value is int
              ? value
              : int.tryParse(value.toString());
      if (parsed == null || parsed < 1 || parsed > 65535) {
        throw FormatException('Invalid $key: use a port from 1 to 65535.');
      }
      return parsed;
    }

    final profile = ServerProfile(
      name: (json['name'] ?? 'Node').toString(),
      proxyHost: (json['proxy_host'] ?? '').toString(),
      proxyPort: port('proxy_port', 80),
      connectionMethod: method,
      useTls: method != 'http_upgrade',
      sni: (json['sni'] ?? '').toString(),
      payload: (json['payload'] ?? '').toString(),
      sshHost: (json['ssh_host'] ?? '').toString(),
      sshPort: port('ssh_port', 22),
      sshUser: (json['ssh_user'] ?? '').toString(),
      sshPass: (json['ssh_pass'] ?? '').toString(),
    );
    _validateServerProfile(profile);
    return profile;
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'proxy_host': proxyHost,
        'proxy_port': proxyPort,
        'connection_method': connectionMethod,
        'use_tls': useTls,
        'sni': sni,
        'payload': payload,
        'ssh_host': sshHost,
        'ssh_port': sshPort,
        'ssh_user': sshUser,
        'ssh_pass': sshPass,
      };
}

void _validateServerProfile(ServerProfile p) {
  const methods = {'http_upgrade', 'tls_http_upgrade', 'tls_direct'};
  if (p.name.trim().isEmpty) throw const FormatException('Profile name is required.');
  if (p.proxyHost.trim().isEmpty || RegExp(r'[\s/]').hasMatch(p.proxyHost)) {
    throw const FormatException('A valid proxy_host is required.');
  }
  if (p.proxyPort < 1 || p.proxyPort > 65535) {
    throw const FormatException('proxy_port must be between 1 and 65535.');
  }
  if (p.sshHost.trim().isEmpty || RegExp(r'[\s/]').hasMatch(p.sshHost)) {
    throw const FormatException('A valid ssh_host is required.');
  }
  if (p.sshPort < 1 || p.sshPort > 65535) {
    throw const FormatException('ssh_port must be between 1 and 65535.');
  }
  if (p.sshUser.trim().isEmpty || p.sshPass.isEmpty) {
    throw const FormatException('ssh_user and ssh_pass are required.');
  }
  if (!methods.contains(p.connectionMethod)) {
    throw FormatException('Unsupported connection_method: ${p.connectionMethod}');
  }
  if (p.connectionMethod != 'tls_direct' && p.payload.trim().isEmpty) {
    throw const FormatException('HTTP payload is required for this connection method.');
  }
}

void _validateFolderData({
  required String folderName,
  required int expiresAt,
  required List<ServerProfile> profiles,
}) {
  if (folderName.trim().isEmpty) throw const FormatException('folder_name is required.');
  if (expiresAt < 0) throw const FormatException('expires_at cannot be negative.');
  if (profiles.isEmpty) throw const FormatException('Folder must contain at least one profile.');
  if (profiles.length > 64) throw const FormatException('Folder cannot contain more than 64 profiles.');
  for (final profile in profiles) {
    _validateServerProfile(profile);
  }
}

class DecryptedFolderData {
  final String folderName;
  final int expiresAt;
  final bool autoStart;
  final List<ServerProfile> profiles;

  DecryptedFolderData({
    required this.folderName,
    required this.expiresAt,
    required this.autoStart,
    required this.profiles,
  });
}

class FolderCrypto {
  static Future<String> encryptFolder({
    required String folderName,
    required int expiresAt,
    required bool autoStart,
    required List<ServerProfile> profiles,
    List<int>? nonceOverride,
  }) async {
    final payloadMap = {
      'folder_name': folderName,
      'expires_at': expiresAt,
      'auto_start': autoStart,
      'profiles': profiles.map((p) => p.toJson()).toList(),
    };
    _validateFolderData(
      folderName: folderName,
      expiresAt: expiresAt,
      profiles: profiles,
    );
    final plainBytes = utf8.encode(jsonEncode(payloadMap));

    final algorithm = AesGcm.with256bits();
    final secretKey = SecretKey(utf8.encode(sharedAesKey));
    final nonce = nonceOverride ?? algorithm.newNonce();

    final secretBox = await algorithm.encrypt(
      plainBytes,
      secretKey: secretKey,
      nonce: nonce,
    );

    final combined = <int>[
      ...secretBox.nonce,
      ...secretBox.cipherText,
      ...secretBox.mac.bytes,
    ];
    return base64Encode(combined);
  }

  static Future<DecryptedFolderData> decryptFolder(String base64Input) async {
    final raw = base64Decode(base64Input.trim());
    if (raw.length < 28) {
      throw Exception('Corrupted .folder file');
    }
    final nonce = raw.sublist(0, 12);
    final macBytes = raw.sublist(raw.length - 16);
    final cipherText = raw.sublist(12, raw.length - 16);

    final algorithm = AesGcm.with256bits();
    final secretKey = SecretKey(utf8.encode(sharedAesKey));
    final secretBox = SecretBox(cipherText, nonce: nonce, mac: Mac(macBytes));

    final plainBytes = await algorithm.decrypt(secretBox, secretKey: secretKey);
    final map = jsonDecode(utf8.decode(plainBytes)) as Map<String, dynamic>;
    final rawProfiles = (map['profiles'] as List<dynamic>? ?? []);
    final folderName = (map['folder_name'] ?? 'Imported-Folder').toString();
    final rawExpiry = map['expires_at'] ?? 0;
    if (rawExpiry is! int) {
      throw const FormatException('expires_at must be an integer Unix timestamp.');
    }
    final rawAutoStart = map['auto_start'] ?? true;
    if (rawAutoStart is! bool) {
      throw const FormatException('auto_start must be true or false.');
    }
    final profiles = rawProfiles.map((e) {
      if (e is! Map) throw const FormatException('Each profile must be a JSON object.');
      return ServerProfile.fromJson(Map<String, dynamic>.from(e));
    }).toList();
    _validateFolderData(
      folderName: folderName,
      expiresAt: rawExpiry,
      profiles: profiles,
    );

    return DecryptedFolderData(
      folderName: folderName,
      expiresAt: rawExpiry,
      autoStart: rawAutoStart,
      profiles: profiles,
    );
  }
}

class AnimatedSplashScreen extends StatefulWidget {
  const AnimatedSplashScreen({super.key});

  @override
  State<AnimatedSplashScreen> createState() => _AnimatedSplashScreenState();
}

class _AnimatedSplashScreenState extends State<AnimatedSplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fadeAnim;
  late final Animation<double> _scaleAnim;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2600),
    )..forward();

    _fadeAnim = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.0, 0.55, curve: Curves.easeOutCubic),
    );
    _scaleAnim = Tween<double>(begin: 0.82, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 0.6, curve: Curves.easeOutBack),
      ),
    );

    Timer(const Duration(milliseconds: 2700), () {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        PageRouteBuilder(
          transitionDuration: const Duration(milliseconds: 500),
          pageBuilder: (_, __, ___) => const ClientDashboardScreen(),
          transitionsBuilder: (_, anim, __, child) =>
              FadeTransition(opacity: anim, child: child),
        ),
      );
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, -0.05),
            radius: 1.15,
            colors: [
              Color(0xFF103832),
              Color(0xFF0A0F14),
            ],
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (!reduceMotion)
              AnimatedBuilder(
                animation: _controller,
                builder: (_, __) => CustomPaint(
                  painter: _SplashRipplePainter(progress: _controller.value),
                ),
              ),
            Center(
              child: FadeTransition(
                opacity: _fadeAnim,
                child: ScaleTransition(
                  scale: _scaleAnim,
                  child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xFF00E5A8).withOpacity(0.12),
                      border: Border.all(
                        color: const Color(0xFF00E5A8).withOpacity(0.55),
                        width: 2,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF00E5A8).withOpacity(0.28),
                          blurRadius: 32,
                          spreadRadius: 4,
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.wifi_tethering_rounded,
                      size: 68,
                      color: Color(0xFF00E5A8),
                    ),
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    'FiWi Wi-Fi',
                    style: TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'For Us Many Ones',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 2.0,
                      color: Color(0xFF00E5A8),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
          ],
        ),
      ),
    );
  }
}

class _SplashRipplePainter extends CustomPainter {
  const _SplashRipplePainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.46);
    final maxRadius = math.sqrt(size.width * size.width + size.height * size.height) * 0.62;
    const waveCount = 4;

    for (var i = 0; i < waveCount; i++) {
      final start = i * 0.16;
      final local = ((progress - start) / (1.0 - start)).clamp(0.0, 1.0);
      if (local <= 0.0 || local >= 1.0) continue;

      final eased = Curves.easeOutCubic.transform(local);
      final radius = 36.0 + (maxRadius - 36.0) * eased;
      final opacity = (1.0 - eased) * 0.28;

      final paint = Paint()
        ..color = const Color(0xFF00E5A8).withOpacity(opacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0 - (1.2 * eased);

      canvas.drawCircle(center, radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SplashRipplePainter oldDelegate) =>
      oldDelegate.progress != progress;
}
class ClientDashboardScreen extends StatefulWidget {
  const ClientDashboardScreen({super.key});

  @override
  State<ClientDashboardScreen> createState() => _ClientDashboardScreenState();
}

class _ClientDashboardScreenState extends State<ClientDashboardScreen>
    with WidgetsBindingObserver {
  Timer? _pollTimer;
  bool _isForeground = true;
  bool _routerReachable = false;
  bool _running = false;
  String _status = 'SEARCHING ROUTER';
  String _folderName = 'None';
  String _activeName = '-';
  int _activeIndex = 0;
  int _totalConfigs = 0;
  int _expiresAt = 0;

  // Radio telemetry is optional; null means the modem has not supplied a reading.
  int? _signalBars;
  int? _signalDbm;
  bool _signalAvailable = false;
  String _networkType = '';
  String _carrier = '';

  List<String> _rawLogs = [];
  List<String> _activityEntries = [];
  DateTime? _connectedSince;
  int _secretTapCount = 0;
  int _selectedTab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadActivityLog();
    _fetchStatus();
    _startPolling();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isForeground = state == AppLifecycleState.resumed;
    if (_isForeground) {
      _fetchStatus();
      _startPolling();
    } else {
      _pollTimer?.cancel();
    }
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (_isForeground) _fetchStatus();
    });
  }

  Future<void> _loadActivityLog() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _activityEntries = prefs.getStringList('customer_activity_log') ?? [];
    });
  }

  void _recordActivity(String message) {
    final now = DateTime.now();
    final stamp = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')} '
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    setState(() {
      _activityEntries.insert(0, '$stamp • $message');
      if (_activityEntries.length > 40) {
        _activityEntries.removeRange(40, _activityEntries.length);
      }
    });
    SharedPreferences.getInstance().then((prefs) {
      prefs.setStringList('customer_activity_log', List<String>.from(_activityEntries));
    });
  }

  Future<void> _clearActivityLog() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('customer_activity_log');
    if (!mounted) return;
    setState(() {
      _activityEntries = [];
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _fetchStatus() async {
    try {
      final res = await http
          .get(Uri.parse(routerUrl('/api/status')))
          .timeout(const Duration(seconds: 2));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (!mounted) return;
        final newStatus = (data['status'] ?? 'IDLE').toString();
        final wasReachable = _routerReachable;
        final previousStatus = _status;
        final previousFolderName = _folderName;
        final rawBars = data['signal_bars'];
        final rawDbm = data['signal_dbm'];
        final reportedNetwork = (data['network_type'] ?? '').toString();
        final signalAvailable = data['signal_available'] == true ||
            (data['signal_available'] == null &&
                rawDbm is num &&
                rawDbm > -120 &&
                reportedNetwork != 'NO MODEM');
        setState(() {
          _routerReachable = true;
          _running = data['running'] ?? false;
          _status = newStatus;
          _folderName =
              (data['folder_name'] ?? '').isEmpty ? 'None' : data['folder_name'];
          _activeName =
              (data['active_name'] ?? '').isEmpty ? '-' : data['active_name'];
          _activeIndex = data['active_index'] ?? 0;
          _totalConfigs = data['total_configs'] ?? 0;
          _expiresAt = data['expires_at'] ?? 0;

          // Only display radio measurements explicitly supplied by the gateway.
          _signalAvailable = signalAvailable;
          _signalBars = signalAvailable && rawBars is num
              ? rawBars.toInt().clamp(0, 4)
              : null;
          _signalDbm = signalAvailable && rawDbm is num
              ? rawDbm.toInt()
              : null;
          _networkType = reportedNetwork == 'NO MODEM' ? '' : reportedNetwork;
          _carrier = (data['carrier'] ?? '').toString();

          _rawLogs = List<String>.from(data['logs'] ?? []);
          if (newStatus == 'CONNECTED') {
            _connectedSince ??= DateTime.now();
          } else {
            _connectedSince = null;
          }
        });

        if (!wasReachable) _recordActivity('FiWi router is available');
        if (previousStatus != newStatus && newStatus == 'CONNECTED') {
          _recordActivity('FiWi connection established');
        } else if (previousStatus == 'CONNECTED' && newStatus == 'EXPIRED') {
          _recordActivity('Service subscription has expired');
        } else if (previousStatus == 'CONNECTED' && newStatus != 'CONNECTED') {
          _recordActivity('Connection interrupted; FiWi is recovering');
        }
        if (previousFolderName != 'None' &&
            _folderName != previousFolderName &&
            _folderName != 'None') {
          _recordActivity('FiWi configuration updated');
        }
      }
    } catch (_) {
      if (!mounted) return;
      final wasReachable = _routerReachable;
      setState(() {
        _routerReachable = false;
        _status = 'ROUTER OFFLINE';
        _signalAvailable = false;
        _signalBars = null;
        _signalDbm = null;
        _connectedSince = null;
      });
      if (wasReachable) _recordActivity('FiWi router connection lost');
    }
  }

  Future<void> _sendControl(String action) async {
    try {
      await http.get(Uri.parse(routerUrl('/api/control?action=$action')));
      await Future.delayed(const Duration(milliseconds: 300));
      _fetchStatus();
    } catch (_) {
      _showSnack('Connect to FiWi Wi-Fi router first.');
    }
  }

  Future<void> _importAndPushFolder() async {
  final platformFile = await FilePicker.pickFile(type: FileType.any);
  if (platformFile == null) return;

  try {
    // Read file data using the current FilePicker API.
    final bytes = await platformFile.readAsBytes();
    if (bytes == null) {
      _showSnack('Could not read file content.');
      return;
    }
    final encryptedContent = utf8.decode(bytes);

    // The rest of your logic remains unchanged
    await FolderCrypto.decryptFolder(encryptedContent);

    final res = await http.post(
      Uri.parse(routerUrl('/api/upload')),
      body: encryptedContent.trim(),
    );
    if (res.statusCode == 200) {
      _showSnack('Locked .folder activated on router!');
      _fetchStatus();
    } else {
      _showSnack('Router rejected .folder file.');
    }
  } catch (_) {
    _showSnack('Invalid or incompatible .folder file.');
  }
  }

  void _handleSecretTap() {
    _secretTapCount++;
    if (_secretTapCount >= 5) {
      _secretTapCount = 0;
      _handleDevAccess();
    }
  }

  Future<void> _handleDevAccess() async {
    if (compiledDevPin.isNotEmpty) {
      _showPinUnlockDialog(compiledDevPin, isCompiledHardcoded: true);
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    final savedPin = prefs.getString('dev_master_pin');
    if (savedPin == null || savedPin.isEmpty) {
      _showFirstTimePinSetup(prefs);
    } else {
      _showPinUnlockDialog(savedPin, isCompiledHardcoded: false);
    }
  }

  void _showFirstTimePinSetup(SharedPreferences prefs) {
    final pinCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF121A24),
        title: const Text('First-Time Dev PIN Setup'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Set your Dev PIN. Add DEV_PIN in GitHub Secrets to bake your PIN permanently into exported APKs.',
              style: TextStyle(fontSize: 13, color: Colors.white70),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: pinCtrl,
              keyboardType: TextInputType.number,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Create PIN (min 4 digits)'),
            ),
            TextField(
              controller: confirmCtrl,
              keyboardType: TextInputType.number,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Confirm PIN'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF00E5A8),
              foregroundColor: Colors.black,
            ),
            onPressed: () async {
              final p1 = pinCtrl.text.trim();
              final p2 = confirmCtrl.text.trim();
              if (p1.length < 4 || p1 != p2) {
                _showSnack('PINs must match and be at least 4 digits.');
                return;
              }
              await prefs.setString('dev_master_pin', p1);
              if (!ctx.mounted) return;
              Navigator.pop(ctx);
              _openDevBuilder(isCompiledHardcoded: false);
            },
            child: const Text('Save & Open Dev'),
          ),
        ],
      ),
    );
  }

  void _showPinUnlockDialog(String expectedPin, {required bool isCompiledHardcoded}) {
    final pinCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF121A24),
        title: const Text('FiWi Dev Area'),
        content: TextField(
          controller: pinCtrl,
          keyboardType: TextInputType.number,
          obscureText: true,
          decoration: const InputDecoration(labelText: 'Enter Master Dev PIN'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF00E5A8),
              foregroundColor: Colors.black,
            ),
            onPressed: () {
              if (pinCtrl.text.trim() == expectedPin) {
                Navigator.pop(ctx);
                _openDevBuilder(isCompiledHardcoded: isCompiledHardcoded);
              } else {
                Navigator.pop(ctx);
                _showSnack('Incorrect Dev PIN');
              }
            },
            child: const Text('Unlock'),
          ),
        ],
      ),
    );
  }

  void _openDevBuilder({required bool isCompiledHardcoded}) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => DevBuilderScreen(
          initialLogs: _rawLogs,
          isCompiledHardcoded: isCompiledHardcoded,
        ),
      ),
    ).then((_) => _fetchStatus());
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  String _daysRemainingLabel() {
    if (_expiresAt == 0) return 'Unlimited';
    final exp = DateTime.fromMillisecondsSinceEpoch(_expiresAt * 1000);
    final diff = exp.difference(DateTime.now());
    if (diff.isNegative) return 'Expired';
    if (diff.inDays >= 1) return '${diff.inDays}d ${diff.inHours % 24}h left';
    return '${math.max(1, diff.inHours)}h left';
  }

  String _expiryDateLabel() {
    if (_expiresAt == 0) return 'No Expiry';
    final dt = DateTime.fromMillisecondsSinceEpoch(_expiresAt * 1000);
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
  }

  String _uptimeLabel() {
    if (_connectedSince == null) return '00:00:00';
    final d = DateTime.now().difference(_connectedSince!);
    final h = d.inHours.toString().padLeft(2, '0');
    final m = (d.inMinutes % 60).toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  String _signalQualityText() {
    if (!_routerReachable) return 'Gateway unavailable';
    if (!_signalAvailable || _signalBars == null) return 'Radio readings unavailable';
    final quality = _signalBars == 4
        ? 'Excellent'
        : _signalBars == 3
            ? 'Strong'
            : _signalBars == 2
                ? 'Fair'
                : _signalBars == 1
                    ? 'Weak'
                    : 'Very weak';
    return _signalDbm == null ? quality : '$quality ($_signalDbm dBm)';
  }

  double _healthScore() {
    if (!_routerReachable) return 0.0;
    if (_status == 'CONNECTED') return 1.0;
    if (_status == 'CONNECTING') return 0.55;
    return 0.25;
  }

  Widget _buildSignalBarsWidget() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: List.generate(4, (index) {
        final active = _routerReachable &&
            _signalAvailable &&
            _signalBars != null &&
            index < _signalBars!;
        return Container(
          width: 5,
          height: 7.0 + (index * 4.0),
          margin: const EdgeInsets.only(left: 3),
          decoration: BoxDecoration(
            color: active ? const Color(0xFF00E5A8) : Colors.white24,
            borderRadius: BorderRadius.circular(2),
          ),
        );
      }),
    );
  }


  Widget _buildCellularPage() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0E1D22), Color(0xFF0A0F14), Color(0xFF090D12)],
        ),
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('FiWi Cellular', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: Colors.white)),
                const SizedBox(height: 4),
                const Text('Your mobile network connection', style: TextStyle(fontSize: 13, color: Color(0xFF00E5A8))),
                const SizedBox(height: 24),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(color: const Color(0xFF121A24), borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white10)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(11),
                            decoration: BoxDecoration(color: const Color(0xFF00E5A8).withOpacity(0.12), borderRadius: BorderRadius.circular(12)),
                            child: const Icon(Icons.cell_tower_rounded, color: Color(0xFF00E5A8), size: 25),
                          ),
                          const SizedBox(width: 12),
                          const Expanded(child: Text('Cellular connection', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold))),
                          _buildSignalBarsWidget(),
                        ],
                      ),
                      const SizedBox(height: 20),
                      Text(_signalQualityText(), style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 8),
                      _cellularDetailRow('Network type', _networkType.isEmpty ? 'Not reported' : _networkType),
                      if (_carrier.isNotEmpty) _cellularDetailRow('Carrier', _carrier),
                      _cellularDetailRow('Signal level', _signalDbm == null ? 'Unavailable' : '$_signalDbm dBm'),
                      _cellularDetailRow('Gateway', _routerReachable ? 'Connected' : 'Unavailable'),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(color: const Color(0xFF121A24), borderRadius: BorderRadius.circular(20), border: Border.all(color: const Color(0xFF00E5A8).withOpacity(0.22))),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Expanded(child: Text('Advanced cellular controls', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold))),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(color: const Color(0xFF00E5A8).withOpacity(0.12), borderRadius: BorderRadius.circular(20), border: Border.all(color: const Color(0xFF00E5A8).withOpacity(0.35))),
                            child: const Text('COMING SOON', style: TextStyle(color: Color(0xFF00E5A8), fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: 0.7)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      const Text('Modem controls are not available on the current non-QMI device. FiWi will introduce supported controls when compatible modem hardware is connected.', style: TextStyle(color: Colors.white60, fontSize: 13, height: 1.45)),
                      const SizedBox(height: 16),
                      _comingSoonFeature(Icons.tune_rounded, 'Band and network selection'),
                      _comingSoonFeature(Icons.settings_input_antenna_rounded, 'Modem management'),
                      _comingSoonFeature(Icons.monitor_heart_outlined, 'Advanced radio diagnostics'),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                const Text('Available cellular readings depend on the modem and the information it exposes to the gateway.', style: TextStyle(color: Colors.white38, fontSize: 11, height: 1.4)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _cellularDetailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Expanded(child: Text(label, style: const TextStyle(color: Colors.white54, fontSize: 12))),
          Text(value, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _comingSoonFeature(IconData icon, String label) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(icon, size: 17, color: Colors.white38),
          const SizedBox(width: 10),
          Text(label, style: const TextStyle(color: Colors.white54, fontSize: 12)),
          const Spacer(),
          const Icon(Icons.lock_outline_rounded, size: 15, color: Colors.white24),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final connected = _status == 'CONNECTED';
    final connecting = _status == 'CONNECTING';
    final expired = _status == 'EXPIRED';
    final statusColor = connected
        ? const Color(0xFF00E5A8)
        : connecting
            ? Colors.amberAccent
            : expired
                ? Colors.orangeAccent
                : Colors.white70;

    return Scaffold(
      body: _selectedTab == 0 ? Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF0E1D22),
              Color(0xFF0A0F14),
              Color(0xFF090D12),
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(22),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final modelWidth = (constraints.maxWidth * 0.46)
                            .clamp(148.0, 190.0)
                            .toDouble();
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: GestureDetector(
                                onTap: _handleSecretTap,
                                child: const Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'FiWi WiFi',
                                      style: TextStyle(
                                        fontSize: 28,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                      ),
                                    ),
                                    SizedBox(height: 4),
                                    Text(
                                      'Your connection, simplified',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: Color(0xFF00E5A8),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Router3DModel(width: modelWidth),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 20),
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: const Color(0xFF121A24),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: statusColor.withOpacity(0.3)),
                      ),
                      child: Column(
                        children: [
                          Icon(
                            connected
                                ? Icons.wifi_rounded
                                : connecting
                                    ? Icons.wifi_find_rounded
                                    : expired
                                        ? Icons.event_busy_rounded
                                        : Icons.wifi_off_rounded,
                            size: 58,
                            color: statusColor,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            connected
                                ? 'FiWi is connected'
                                : connecting
                                    ? 'Connecting'
                                    : expired
                                        ? 'Subscription expired'
                                        : _routerReachable
                                            ? 'FiWi is preparing'
                                            : 'FiWi device unavailable',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: statusColor,
                              fontSize: 21,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            expired
                                ? 'Renew your FiWi package to restore service.'
                                : _routerReachable
                                    ? 'Your FiWi connection is being managed automatically.'
                                    : 'Connect to your FiWi Wi-Fi network to check its status.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white60,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: const Color(0xFF121A24),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: Colors.white10),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(11),
                            decoration: BoxDecoration(
                              color: const Color(0xFF00E5A8).withOpacity(0.12),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              Icons.cell_tower_rounded,
                              color: Color(0xFF00E5A8),
                              size: 24,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'FiWi Cellular',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  _signalQualityText(),
                                  style: const TextStyle(
                                    color: Colors.white60,
                                    fontSize: 12,
                                  ),
                                ),
                                if (_networkType.isNotEmpty) ...[
                                  const SizedBox(height: 3),
                                  Text(
                                    _networkType,
                                    style: const TextStyle(
                                      color: Colors.white38,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          _buildSignalBarsWidget(),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFF121A24),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: Colors.white10),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.history_rounded,
                                  color: Color(0xFF00E5A8), size: 20),
                              const SizedBox(width: 9),
                              const Expanded(
                                child: Text(
                                  'Recent activity',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (_activityEntries.isNotEmpty)
                                TextButton(
                                  onPressed: _clearActivityLog,
                                  style: TextButton.styleFrom(
                                    foregroundColor: Colors.white54,
                                    padding: const EdgeInsets.symmetric(horizontal: 8),
                                    minimumSize: const Size(0, 30),
                                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  child: const Text(
                                    'Clear',
                                    style: TextStyle(fontSize: 12),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          if (_activityEntries.isEmpty)
                            const Text(
                              'No recent activity yet.',
                              style: TextStyle(color: Colors.white54, fontSize: 12),
                            )
                          else
                            ..._activityEntries.take(4).map(
                              (entry) => Padding(
                                padding: const EdgeInsets.symmetric(vertical: 5),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Icon(Icons.circle,
                                        color: Color(0xFF00E5A8), size: 6),
                                    const SizedBox(width: 9),
                                    Expanded(
                                      child: Text(
                                        entry,
                                        style: const TextStyle(
                                          color: Colors.white70,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFF121A24),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: Colors.white10),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.lock_outline_rounded,
                              color: Colors.white54, size: 22),
                          SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'FiWi configuration',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                SizedBox(height: 4),
                                Text(
                                  'Updates are delivered securely through the FiWi app.',
                                  style: TextStyle(
                                    color: Colors.white54,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(Icons.lock_rounded,
                              color: Colors.white38, size: 18),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ) : _buildCellularPage(),
      bottomNavigationBar: NavigationBar(
        backgroundColor: const Color(0xFF101820),
        indicatorColor: const Color(0xFF00E5A8).withOpacity(0.16),
        selectedIndex: _selectedTab,
        onDestinationSelected: (index) => setState(() => _selectedTab = index),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.cell_tower_outlined), selectedIcon: Icon(Icons.cell_tower_rounded), label: 'Cellular'),
        ],
      ),
    );
  }

  Widget _analyticsTile({
    required IconData icon,
    required String label,
    required String value,
    required String sub,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF121A24),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: const Color(0xFF00E5A8)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: Colors.white60),
                ),
              ),
            ],
          ),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11, color: Colors.white54),
          ),
        ],
      ),
    );
  }
}
class DevBuilderScreen extends StatefulWidget {
  final List<String> initialLogs;
  final bool isCompiledHardcoded;
  const DevBuilderScreen({
    super.key,
    required this.initialLogs,
    required this.isCompiledHardcoded,
  });

  @override
  State<DevBuilderScreen> createState() => _DevBuilderScreenState();
}

class _DevBuilderScreenState extends State<DevBuilderScreen> {
  final _folderNameCtrl = TextEditingController(text: 'FiWi-Jamaica-Pro');
  DateTime? _selectedExpiryDate = DateTime.now().add(const Duration(days: 30));
  bool _autoStart = true;
  bool _debugLogMode = false; // False = INFO only, True = Full DEBUG
  final List<ServerProfile> _profiles = [];
  late List<String> _logs;

  @override
  void initState() {
    super.initState();
    _logs = List<String>.from(widget.initialLogs);
  }

  Future<void> _refreshDevLogs() async {
    try {
      final res = await http
          .get(Uri.parse(routerUrl('/api/status')))
          .timeout(const Duration(seconds: 2));
      if (res.statusCode == 200 && mounted) {
        final data = jsonDecode(res.body);
        setState(() {
          _logs = List<String>.from(data['logs'] ?? []);
        });
      }
    } catch (_) {}
  }

  Future<void> _clearDevLogs() async {
    try {
      await http
          .post(Uri.parse(routerUrl('/api/logs/clear')))
          .timeout(const Duration(seconds: 2));
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _logs = [];
    });
  }

  List<String> get _filteredLogs {
    if (_debugLogMode) return _logs;
    return _logs.where((line) {
      final lower = line.toLowerCase();
      return lower.contains('connected') ||
          lower.contains('started') ||
          lower.contains('stopped') ||
          lower.contains('loaded') ||
          lower.contains('error') ||
          lower.contains('expired') ||
          lower.contains('rotating');
    }).toList();
  }

  Future<void> _pickExpiryDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedExpiryDate ?? now.add(const Duration(days: 30)),
      firstDate: now,
      lastDate: DateTime(now.year + 5),
    );
    if (picked != null) {
      setState(() {
        _selectedExpiryDate =
            DateTime(picked.year, picked.month, picked.day, 23, 59, 59);
      });
    }
  }

  Future<void> _loadExistingFolderIntoBuilder() async {
    final selectedFile = await FilePicker.pickFile(type: FileType.any);
    if (selectedFile == null) return;

    try {
      final bytes = await selectedFile.readAsBytes();
      if (bytes == null) {
        throw Exception('Could not read the selected file.');
      }

      final content = utf8.decode(bytes).trim();
      final decoded = await FolderCrypto.decryptFolder(content);

      if (!mounted) return;
      setState(() {
        _folderNameCtrl.text = decoded.folderName;
        _selectedExpiryDate = decoded.expiresAt == 0
            ? null
            : DateTime.fromMillisecondsSinceEpoch(
                decoded.expiresAt * 1000,
              );
        _autoStart = decoded.autoStart;
        _profiles
          ..clear()
          ..addAll(decoded.profiles);
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Configuration folder loaded for editing.')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to decrypt or read .folder file.')),
      );
    }
  }


  Future<void> _pasteConfigTemplate() async {
    final controller = TextEditingController(
      text: '''{
  "name": "Server 01",
  "connection_method": "http_upgrade",
  "proxy_host": "proxy.example.com",
  "proxy_port": 80,
  "payload": "YOUR_HTTP_PAYLOAD",
  "ssh_host": "ssh.example.com",
  "ssh_port": 22,
  "ssh_user": "YOUR_USERNAME",
  "ssh_pass": "YOUR_PASSWORD"
}''',
    );
    final raw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF121A24),
        title: const Text('Paste Config Template'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Paste one profile object or a JSON array of profiles. All entries are checked before anything is added.',
                  style: TextStyle(color: Colors.white70, fontSize: 12),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: controller,
                  minLines: 8,
                  maxLines: 14,
                  keyboardType: TextInputType.multiline,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    hintText: 'Paste profile JSON here',
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('Import Profiles')),
        ],
      ),
    );
    if (raw == null || raw.trim().isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      final entries = decoded is List ? decoded : [decoded];
      if (entries.isEmpty) throw const FormatException('No profiles supplied.');
      final imported = <ServerProfile>[];
      for (final entry in entries) {
        if (entry is! Map) throw const FormatException('Each profile must be a JSON object.');
        final map = Map<String, dynamic>.from(entry);
        String requiredText(String key) {
          final value = map[key];
          if (value == null || value.toString().trim().isEmpty) {
            throw FormatException('Missing required field: $key');
          }
          return value.toString();
        }
        int port(String key, int fallback) {
          final value = map[key];
          final parsed = value == null ? fallback : int.tryParse(value.toString());
          if (parsed == null || parsed < 1 || parsed > 65535) {
            throw FormatException('Invalid port: $key (use 1–65535).');
          }
          return parsed;
        }
        final method = map['connection_method']?.toString() ??
            (map['use_tls'] == true ? 'tls_http_upgrade' : 'http_upgrade');
        const supportedMethods = {'http_upgrade', 'tls_http_upgrade', 'tls_direct'};
        if (!supportedMethods.contains(method)) {
          throw FormatException('Unsupported connection_method: $method');
        }
        final payload = method == 'tls_direct'
            ? (map['payload']?.toString() ?? '')
            : requiredText('payload');
        imported.add(ServerProfile(
          name: (map['name']?.toString().trim().isNotEmpty ?? false)
              ? map['name'].toString().trim()
              : 'Node ${_profiles.length + imported.length + 1}',
          proxyHost: requiredText('proxy_host').trim(),
          proxyPort: port('proxy_port', 80),
          connectionMethod: method,
          useTls: method != 'http_upgrade',
          sni: map['sni']?.toString() ?? '',
          payload: payload,
          sshHost: requiredText('ssh_host').trim(),
          sshPort: port('ssh_port', 22),
          sshUser: requiredText('ssh_user').trim(),
          sshPass: requiredText('ssh_pass'),
        ));
      }
      if (!mounted) return;
      setState(() => _profiles.addAll(imported));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${imported.length} profile(s) imported.')),
      );
    } catch (e) {
      if (!mounted) return;
      final message = e is FormatException ? e.message : 'Check the JSON structure and required profile fields.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Import failed: $message')),
      );
    }
  }

  void _addOrEditProfile([int? editIndex]) {
    final existing = editIndex != null ? _profiles[editIndex] : null;
    final nameCtrl =
        TextEditingController(text: existing?.name ?? 'Node ${_profiles.length + 1}');
    final proxyHostCtrl = TextEditingController(text: existing?.proxyHost ?? '');
    final proxyPortCtrl =
        TextEditingController(text: (existing?.proxyPort ?? 80).toString());
    final payloadCtrl = TextEditingController(
      text: existing?.payload ??
          'GET / HTTP/1.1[crlf]Host: [host][crlf]Upgrade: websocket[crlf][crlf]',
    );
    final sshHostCtrl = TextEditingController(text: existing?.sshHost ?? '');
    final sshPortCtrl =
        TextEditingController(text: (existing?.sshPort ?? 22).toString());
    final sshUserCtrl = TextEditingController(text: existing?.sshUser ?? '');
    final sshPassCtrl = TextEditingController(text: existing?.sshPass ?? '');
    final sniCtrl = TextEditingController(text: existing?.sni ?? '');
    String selectedMethod = existing?.connectionMethod ??
        ((existing?.useTls ?? false) ? 'tls_http_upgrade' : 'http_upgrade');

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF121A24),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
            left: 16,
            right: 16,
            top: 16,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  editIndex == null ? 'Add Server Config' : 'Edit Server Config',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Node Label'),
                ),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: proxyHostCtrl,
                        decoration:
                            const InputDecoration(labelText: 'WS/CDN Proxy Host'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: proxyPortCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Port'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: selectedMethod,
                  decoration: const InputDecoration(labelText: 'Connection Method'),
                  items: const [
                    DropdownMenuItem(
                      value: 'http_upgrade',
                      child: Text('HTTP Payload → 101 Upgrade → SSH'),
                    ),
                    DropdownMenuItem(
                      value: 'tls_http_upgrade',
                      child: Text('TLS/SNI → HTTP Upgrade → SSH'),
                    ),
                    DropdownMenuItem(
                      value: 'tls_direct',
                      child: Text('TLS/SNI → Direct SSH'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setModalState(() => selectedMethod = value);
                    }
                  },
                ),
                if (selectedMethod != 'http_upgrade')
                  TextField(
                    controller: sniCtrl,
                    decoration: const InputDecoration(
                      labelText: 'TLS SNI (blank uses proxy host)',
                    ),
                  ),
                if (selectedMethod != 'tls_direct')
                  TextField(
                    controller: payloadCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'Custom HTTP Payload'),
                  ),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: sshHostCtrl,
                        decoration: const InputDecoration(labelText: 'SSH Host'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: sshPortCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'SSH Port'),
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: sshUserCtrl,
                        decoration: const InputDecoration(labelText: 'SSH User'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: sshPassCtrl,
                        decoration: const InputDecoration(labelText: 'SSH Password'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF00E5A8),
                    foregroundColor: Colors.black,
                    minimumSize: const Size.fromHeight(44),
                  ),
                  onPressed: () {
                    if (selectedMethod != 'tls_direct' && payloadCtrl.text.trim().isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Enter the HTTP payload for this method.')),
                      );
                      return;
                    }
                    final profile = ServerProfile(
                      name: nameCtrl.text.trim(),
                      proxyHost: proxyHostCtrl.text.trim(),
                      proxyPort: int.tryParse(proxyPortCtrl.text.trim()) ?? 80,
                      connectionMethod: selectedMethod,
                      useTls: selectedMethod != 'http_upgrade',
                      sni: sniCtrl.text.trim(),
                      payload: selectedMethod == 'tls_direct' ? '' : payloadCtrl.text,
                      sshHost: sshHostCtrl.text.trim(),
                      sshPort: int.tryParse(sshPortCtrl.text.trim()) ?? 22,
                      sshUser: sshUserCtrl.text.trim(),
                      sshPass: sshPassCtrl.text.trim(),
                    );
                    setState(() {
                      if (editIndex == null) {
                        _profiles.add(profile);
                      } else {
                        _profiles[editIndex] = profile;
                      }
                    });
                    Navigator.pop(ctx);
                  },
                  child: const Text('Save Config to Folder'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<String?> _buildEncryptedString() async {
    if (_profiles.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add or load at least one server config first.')),
      );
      return null;
    }
    final expiresAt = _selectedExpiryDate == null
        ? 0
        : _selectedExpiryDate!.millisecondsSinceEpoch ~/ 1000;

    try {
      return await FolderCrypto.encryptFolder(
        folderName: _folderNameCtrl.text.trim().isEmpty
            ? 'FiWi-Folder'
            : _folderNameCtrl.text.trim(),
        expiresAt: expiresAt,
        autoStart: _autoStart,
        profiles: _profiles,
      );
    } on FormatException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Folder validation failed: ${e.message}')),
        );
      }
      return null;
    }
  }

  Future<void> _pushDirectToRouter() async {
    final encrypted = await _buildEncryptedString();
    if (encrypted == null) return;
    try {
      final res =
          await http.post(Uri.parse(routerUrl('/api/upload')), body: encrypted);
      if (res.statusCode == 200 && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Pushed to router & locked! Exiting Dev Area...')),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Push failed: $e')));
      }
    }
  }

  // In _DevBuilderScreenState, inside _exportAndShareFile() method:

Future<void> _exportAndShareFile() async {
  final encrypted = await _buildEncryptedString();
  if (encrypted == null) return;
  final dir = await getTemporaryDirectory();
  final safeName =
      _folderNameCtrl.text.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
  final file =
      File('${dir.path}/${safeName.isEmpty ? "fiwi_bundle" : safeName}.folder');
  await file.writeAsString(encrypted);

  // --- REPLACE THE OLD SHARE CODE BELOW ---
  // Old code:
  // await Share.shareXFiles([XFile(file.path)], text: 'FiWi Wi-Fi Locked Bundle');

  // New code for share_plus v13+:
  final params = ShareParams(
    files: [XFile(file.path)],
    text: 'FiWi Wi-Fi Locked Bundle',
  );
  await SharePlus.instance.share(params);
}
  @override
  Widget build(BuildContext context) {
    final expiryText = _selectedExpiryDate == null
        ? 'Never Expires'
        : '${_selectedExpiryDate!.year}-${_selectedExpiryDate!.month.toString().padLeft(2, '0')}-${_selectedExpiryDate!.day.toString().padLeft(2, '0')}';

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('FiWi Dev Area'),
          actions: [
            if (widget.isCompiledHardcoded)
              const Padding(
                padding: EdgeInsets.only(right: 8),
                child: Chip(
                  label: Text('APK Locked', style: TextStyle(fontSize: 11)),
                  avatar: Icon(Icons.verified_user, size: 14, color: Color(0xFF00E5A8)),
                ),
              ),
            IconButton(
              icon: const Icon(Icons.folder_open),
              tooltip: 'Load .folder to Edit',
              onPressed: _loadExistingFolderIntoBuilder,
            ),
          ],
          bottom: const TabBar(
            indicatorColor: Color(0xFF00E5A8),
            tabs: [
              Tab(icon: Icon(Icons.build_circle_outlined), text: '.folder Generator'),
              Tab(icon: Icon(Icons.terminal), text: 'Diagnostics Logs'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            // TAB 1: .folder Generator & Editor
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  TextField(
                    controller: _folderNameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Bundle Name (Visible to Client)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.calendar_month),
                          label: Text('Expiry: $expiryText'),
                          onPressed: _pickExpiryDate,
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: 'Set Unlimited Expiry',
                        icon: const Icon(Icons.all_inclusive),
                        onPressed: () => setState(() => _selectedExpiryDate = null),
                      ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Auto-start on gateway'),
                    subtitle: const Text('Start FiWi automatically when the router boots or this folder is installed.'),
                    value: _autoStart,
                    onChanged: (value) => setState(() => _autoStart = value),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          icon: const Icon(Icons.add),
                          label: const Text('Add Config'),
                          onPressed: () => _addOrEditProfile(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.code),
                          label: const Text('Paste JSON'),
                          onPressed: _pasteConfigTemplate,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.folder_open),
                      label: const Text('Import local .folder'),
                      onPressed: _loadExistingFolderIntoBuilder,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: _profiles.isEmpty
                        ? const Center(
                            child: Text(
                              'No server configs in bundle.\nAdd a config or load an existing .folder file.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.white54),
                            ),
                          )
                        : ListView.builder(
                            itemCount: _profiles.length,
                            itemBuilder: (_, i) {
                              final p = _profiles[i];
                              return Card(
                                child: ListTile(
                                  title: Text(p.name),
                                  subtitle:
                                      Text('${p.proxyHost}:${p.proxyPort} → ${p.sshHost}'),
                                  trailing: IconButton(
                                    icon: const Icon(Icons.delete, color: Colors.redAccent),
                                    onPressed: () => setState(() => _profiles.removeAt(i)),
                                  ),
                                  onTap: () => _addOrEditProfile(i),
                                ),
                              );
                            },
                          ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF00E5A8),
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          icon: const Icon(Icons.send),
                          label: const Text(
                            'Push & Lock',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          onPressed: _pushDirectToRouter,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          icon: const Icon(Icons.share),
                          label: const Text('Export .folder'),
                          onPressed: _exportAndShareFile,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // TAB 2: Dev Diagnostics Logs (INFO vs DEBUG)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(value: false, label: Text('INFO')),
                          ButtonSegment(value: true, label: Text('DEBUG (101/Raw)')),
                        ],
                        selected: {_debugLogMode},
                        onSelectionChanged: (s) =>
                            setState(() => _debugLogMode = s.first),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Clear Logs',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: _clearDevLogs,
                          ),
                          IconButton(
                            tooltip: 'Refresh Logs',
                            icon: const Icon(Icons.refresh),
                            onPressed: _refreshDevLogs,
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.black,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: ListView.builder(
                        itemCount: _filteredLogs.length,
                        itemBuilder: (_, i) => Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            _filteredLogs[i],
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                              color: _debugLogMode
                                  ? Colors.amberAccent
                                  : const Color(0xFF00E5A8),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}