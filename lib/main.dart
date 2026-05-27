// ============================================================
// main.dart - Điểm khởi chạy của ứng dụng AppMess
// ------------------------------------------------------------
// File này là điểm vào của toàn bộ ứng dụng: khởi tạo Firebase
// trước, rồi mới chạy giao diện Flutter.
// ============================================================

import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'firebase_options.dart';
import 'screens/splash_screen.dart';
import 'services/friend_service.dart';

void main() async {
  // Đảm bảo Flutter engine sẵn sàng trước khi gọi code native (Firebase)
  WidgetsFlutterBinding.ensureInitialized();

  Object? firebaseInitError;
  try {
    // Khởi tạo kết nối Firebase — bắt buộc gọi trước khi dùng Auth/Firestore
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (e) {
    firebaseInitError = e;
  }

  // Nếu init Firebase lỗi (đặc biệt trên web chưa cấu hình),
  // hiển thị lỗi rõ ràng thay vì trang trắng.
  runApp(AppBootstrap(firebaseInitError: firebaseInitError));
}

class AppBootstrap extends StatelessWidget {
  final Object? firebaseInitError;

  const AppBootstrap({super.key, this.firebaseInitError});

  @override
  Widget build(BuildContext context) {
    if (firebaseInitError != null) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        home: FirebaseConfigErrorScreen(error: firebaseInitError.toString()),
      );
    }
    return const MyApp();
  }
}

class FirebaseConfigErrorScreen extends StatelessWidget {
  final String error;

  const FirebaseConfigErrorScreen({super.key, required this.error});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F7FB),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Card(
            margin: const EdgeInsets.all(20),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Firebase chua duoc cau hinh cho Web',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Ung dung dang chay tren web nhung thieu FirebaseOptions.\n'
                    'Can tao firebase_options.dart bang FlutterFire CLI de dang nhap/chat hoat dong.',
                    style: TextStyle(fontSize: 15, height: 1.4),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEEF3FA),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      error,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Chay lenh sau trong thu muc du an:\n'
                    'flutterfire configure\n'
                    'Sau do sua main.dart de dung DefaultFirebaseOptions.currentPlatform.',
                    style: TextStyle(fontSize: 13, color: Colors.black87, height: 1.4),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Widget gốc — thiết lập theme và màn hình đầu tiên
class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  late final AppLifecycleListener _lifecycleListener;
  final _friendService = FriendService();

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(
      onStateChange: _onStateChanged,
    );
    // Đặt online khi app khởi động (nếu đã đăng nhập)
    _setOnlineIfLoggedIn(true);
  }

  void _onStateChanged(AppLifecycleState state) {
    if (FirebaseAuth.instance.currentUser == null) return;
    if (state == AppLifecycleState.resumed) {
      _friendService.setOnlineStatus(true);
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _friendService.setOnlineStatus(false);
    }
  }

  void _setOnlineIfLoggedIn(bool online) {
    if (FirebaseAuth.instance.currentUser != null) {
      _friendService.setOnlineStatus(online);
    }
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AppMess',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0088CC)),
        useMaterial3: true,
      ),
      home: const SplashScreen(),
    );
  }
}

