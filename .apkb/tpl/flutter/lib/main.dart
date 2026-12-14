import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:webview_flutter/webview_flutter.dart';

const String kTitle = '@@APP_NAME@@';
const String kStartUrl = '@@START_URL@@';
const bool kAsset = @@IS_ASSET@@;
const bool kWatermark = @@WM@@;
const bool kFullscreen = @@FULL@@;
const String kOrientation = '@@ORIENT@@';
const List<String> kPerms = [@@PERMS_DART_RAW@@];

// Minta izin yang dipilih saat build. Izin yang tidak ada di peta ini hanya dideklarasikan di manifest.
Future<void> askPermissions() async {
  final map = <String, Permission>{
    'CAMERA': Permission.camera,
    'RECORD_AUDIO': Permission.microphone,
    'ACCESS_FINE_LOCATION': Permission.locationWhenInUse,
    'ACCESS_COARSE_LOCATION': Permission.locationWhenInUse,
    'READ_EXTERNAL_STORAGE': Permission.storage,
    'WRITE_EXTERNAL_STORAGE': Permission.storage,
    'READ_MEDIA_IMAGES': Permission.photos,
    'READ_MEDIA_VIDEO': Permission.videos,
    'READ_MEDIA_AUDIO': Permission.audio,
    'POST_NOTIFICATIONS': Permission.notification,
    'BLUETOOTH_CONNECT': Permission.bluetoothConnect,
    'BLUETOOTH_SCAN': Permission.bluetoothScan,
    'NEARBY_WIFI_DEVICES': Permission.nearbyWifiDevices,
    'READ_CONTACTS': Permission.contacts,
    'WRITE_CONTACTS': Permission.contacts,
    'READ_PHONE_STATE': Permission.phone,
    'CALL_PHONE': Permission.phone,
    'BODY_SENSORS': Permission.sensors,
    'ACTIVITY_RECOGNITION': Permission.activityRecognition,
  };
  final list = <Permission>[];
  for (final n in kPerms) {
    final p = map[n];
    if (p != null && !list.contains(p)) list.add(p);
  }
  try {
    if (list.isNotEmpty) await list.request();
    if (kPerms.contains('ACCESS_BACKGROUND_LOCATION') && await Permission.locationWhenInUse.isGranted) {
      await Permission.locationAlways.request();
    }
    if (kPerms.contains('MANAGE_EXTERNAL_STORAGE')) {
      await Permission.manageExternalStorage.request();
    }
  } catch (_) {}
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (kOrientation == 'portrait') {
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp, DeviceOrientation.portraitDown]);
  } else if (kOrientation == 'landscape') {
    SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
  }
  if (kFullscreen) {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }
  runApp(const WrapperApp());
}

class WrapperApp extends StatelessWidget {
  const WrapperApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: kTitle,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(useMaterial3: true),
      home: const WebPage(),
    );
  }
}

class WebPage extends StatefulWidget {
  const WebPage({super.key});

  @override
  State<WebPage> createState() => _WebPageState();
}

class _WebPageState extends State<WebPage> {
  late final WebViewController _web;

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white);
    if (kAsset) {
      _web.loadFlutterAsset('assets/www/index.html');
    } else {
      _web.loadRequest(Uri.parse(kStartUrl));
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => askPermissions());
  }

  @override
  Widget build(BuildContext context) {
    final view = Stack(
      children: [
        WebViewWidget(controller: _web),
        if (kWatermark)
          Positioned(
            right: 8,
            bottom: 8,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xB3000000),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  'BUILD WITH HTML TO APK',
                  style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ),
      ],
    );
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (await _web.canGoBack()) {
          await _web.goBack();
        } else {
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        body: kFullscreen ? view : SafeArea(child: view),
      ),
    );
  }
}
