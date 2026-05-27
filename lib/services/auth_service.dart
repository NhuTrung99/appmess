// ============================================================
// auth_service.dart - Dịch vụ xác thực người dùng
// ------------------------------------------------------------
// Quản lý đăng ký (username hoặc email), đăng nhập,
// đăng xuất, đổi mật khẩu, đổi tên, và quên mật khẩu.
//
// HỖ TRỢ 2 LOẠI ĐĂNG KÝ:
// 1. Bằng username: tạo email ảo username@appmess.local
// 2. Bằng email thật: dùng email thật (hỗ trợ quên mật khẩu)
//
// ĐĂNG NHẬP: Tự nhận diện email (có @) hoặc username.
//
// QUAN TRỌNG - Firestore custom database:
// Database Firestore tên "appmess" (không phải "(default)"),
// nên phải dùng FirebaseFirestore.instanceFor() với databaseId.
// ============================================================

import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import '../models/user_model.dart';

class AuthService {
  final FirebaseAuth _auth = FirebaseAuth.instance;

  // Kết nối Firestore với database tên "appmess" (custom, không phải default)
  final FirebaseFirestore _firestore = FirebaseFirestore.instanceFor(
    app: Firebase.app(),
    databaseId: 'appmess',
  );

  // Lấy user hiện tại từ Firestore
  Future<UserModel?> getCurrentUser() async {
    final user = _auth.currentUser;
    if (user == null) return null;

    final doc = await _firestore.collection('users').doc(user.uid).get();
    if (!doc.exists) return null;

    return UserModel.fromJson(doc.data()!);
  }

  // ===== ĐĂNG KÝ =====
  // Hỗ trợ đăng ký bằng username (email ảo) hoặc email thật.
  // Nếu có email → dùng email thật. Nếu không → tạo email ảo username@appmess.local.
  Future<({bool success, String message})> register({
    required String displayName,
    required String username,
    required String password,
    String? email,
  }) async {
    try {
      final useRealEmail = email != null && email.trim().isNotEmpty;
      final authEmail = useRealEmail
          ? email.trim()
          : '${username.toLowerCase()}@appmess.local';

      // Nếu dùng email thật, kiểm tra username có bị trùng không
      // (Firebase Auth chỉ check email, không check username)
      if (useRealEmail) {
        final existing = await _firestore
            .collection('users')
            .where('usernameLower', isEqualTo: username.toLowerCase())
            .get();
        if (existing.docs.isNotEmpty) {
          return (success: false, message: 'Tên đăng nhập đã tồn tại');
        }
      }

      UserCredential credential;
      try {
        credential = await _auth.createUserWithEmailAndPassword(
          email: authEmail,
          password: password,
        );
      } on FirebaseAuthException catch (e) {
        if (e.code == 'email-already-in-use') {
          return (success: false, message: useRealEmail
              ? 'Email đã được sử dụng'
              : 'Tên đăng nhập đã tồn tại');
        } else if (e.code == 'weak-password') {
          return (success: false, message: 'Mật khẩu quá yếu (tối thiểu 6 ký tự)');
        } else if (e.code == 'invalid-email') {
          return (success: false, message: 'Email không hợp lệ');
        } else {
          rethrow;
        }
      }

      final uid = credential.user!.uid;

      await _firestore.collection('users').doc(uid).set({
        'id': uid,
        'displayName': displayName,
        'username': username,
        'email': useRealEmail ? email.trim() : '',
        'password': '',
        'avatarUrl': null,
        'createdAt': DateTime.now().toIso8601String(),
        'usernameLower': username.toLowerCase(),
        'displayNameLower': displayName.toLowerCase(),
      });

      return (success: true, message: 'Đăng ký thành công');
    } on FirebaseAuthException catch (e) {
      if (e.code == 'weak-password') {
        return (success: false, message: 'Mật khẩu quá yếu (tối thiểu 6 ký tự)');
      }
      return (success: false, message: 'Lỗi đăng ký: ${e.message}');
    } catch (e) {
      return (success: false, message: 'Lỗi kết nối, thử lại sau');
    }
  }

  // ===== ĐĂNG NHẬP =====
  // Tự nhận diện: input có @ → dùng như email, không có → thêm @appmess.local
  Future<({bool success, String message})> login({
    required String usernameOrEmail,
    required String password,
  }) async {
    try {
      final input = usernameOrEmail.trim();
      final isEmail = input.contains('@');
      final authEmail = isEmail
          ? input
          : '${input.toLowerCase()}@appmess.local';

      final credential = await _auth.signInWithEmailAndPassword(
        email: authEmail,
        password: password,
      );

      // Đảm bảo Firestore document tồn tại
      final uid = credential.user!.uid;
      final doc = await _firestore.collection('users').doc(uid).get();
      if (!doc.exists) {
        final fallbackName = isEmail ? input.split('@').first : input;
        await _firestore.collection('users').doc(uid).set({
          'id': uid,
          'displayName': fallbackName,
          'username': fallbackName,
          'email': isEmail ? input : '',
          'password': '',
          'avatarUrl': null,
          'createdAt': DateTime.now().toIso8601String(),
          'usernameLower': fallbackName.toLowerCase(),
          'displayNameLower': fallbackName.toLowerCase(),
        });
      }

      // Đặt trạng thái online
      await _firestore.collection('users').doc(uid).update({
        'isOnline': true,
        'lastSeen': FieldValue.serverTimestamp(),
      });

      return (success: true, message: 'Đăng nhập thành công');
    } on FirebaseAuthException catch (e) {
      if (e.code == 'user-not-found' || e.code == 'wrong-password' || e.code == 'invalid-credential') {
        return (success: false, message: 'Sai thông tin đăng nhập');
      }
      return (success: false, message: e.message ?? 'Lỗi đăng nhập');
    } catch (e) {
      return (success: false, message: 'Lỗi: $e');
    }
  }

  // Đăng xuất
  Future<void> logout() async {
    // Đặt offline trước khi đăng xuất
    final uid = _auth.currentUser?.uid;
    if (uid != null) {
      await _firestore.collection('users').doc(uid).update({
        'isOnline': false,
        'lastSeen': FieldValue.serverTimestamp(),
      });
    }
    await _auth.signOut();
  }

  // Kiểm tra đã đăng nhập chưa
  Future<bool> isLoggedIn() async {
    return _auth.currentUser != null;
  }

  // Lấy tất cả users (trừ mình)
  Future<List<UserModel>> getAllUsers() async {
    final currentUid = _auth.currentUser?.uid;
    final snapshot = await _firestore.collection('users').get();
    return snapshot.docs
        .where((doc) => doc.id != currentUid)
        .map((doc) => UserModel.fromJson(doc.data()))
        .toList();
  }

  // ===== QUÊN MẬT KHẨU =====
  // Gửi link đặt lại mật khẩu qua Firebase Auth (chỉ email thật)
  Future<({bool success, String message})> sendPasswordResetEmail(
      String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
      return (
        success: true,
        message:
            'Link đặt lại mật khẩu đã được gửi đến ${email.trim()}',
      );
    } on FirebaseAuthException catch (e) {
      if (e.code == 'user-not-found') {
        return (
          success: false,
          message: 'Không tìm thấy tài khoản với email này',
        );
      } else if (e.code == 'invalid-email') {
        return (success: false, message: 'Email không hợp lệ');
      }
      return (success: false, message: 'Lỗi: ${e.message}');
    } catch (e) {
      return (success: false, message: 'Lỗi kết nối, thử lại sau');
    }
  }

  // ===== CẬP NHẬT EMAIL =====
  // Cho phép user đã đăng ký bằng username thêm email thật
  // (hoặc đổi email). Cần re-authenticate + xác nhận qua email mới.
  Future<({bool success, String message})> updateEmail({
    required String newEmail,
    required String currentPassword,
  }) async {
    try {
      final user = _auth.currentUser;
      if (user == null) {
        return (success: false, message: 'Chưa đăng nhập');
      }

      // Re-authenticate
      final credential = EmailAuthProvider.credential(
        email: user.email!,
        password: currentPassword,
      );
      await user.reauthenticateWithCredential(credential);

      // Gửi link xác nhận đến email mới
      await user.verifyBeforeUpdateEmail(newEmail.trim());

      // Lưu email vào Firestore ngay (Firebase Auth email sẽ đổi sau khi xác nhận)
      await _firestore.collection('users').doc(user.uid).update({
        'email': newEmail.trim(),
      });

      return (
        success: true,
        message: 'Link xác nhận đã gửi đến ${newEmail.trim()}.\n'
            'Kiểm tra hộp thư để hoàn tất cập nhật.',
      );
    } on FirebaseAuthException catch (e) {
      if (e.code == 'wrong-password' || e.code == 'invalid-credential') {
        return (success: false, message: 'Mật khẩu không đúng');
      } else if (e.code == 'invalid-email') {
        return (success: false, message: 'Email không hợp lệ');
      } else if (e.code == 'email-already-in-use') {
        return (
          success: false,
          message: 'Email đã được sử dụng bởi tài khoản khác',
        );
      }
      return (success: false, message: 'Lỗi: ${e.message}');
    } catch (e) {
      return (success: false, message: 'Lỗi: $e');
    }
  }

  // ===== ĐỔI MẬT KHẨU =====
  Future<({bool success, String message})> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    try {
      final user = _auth.currentUser;
      if (user == null) {
        return (success: false, message: 'Chưa đăng nhập');
      }

      // Re-authenticate trước khi đổi mật khẩu
      final credential = EmailAuthProvider.credential(
        email: user.email!,
        password: currentPassword,
      );
      await user.reauthenticateWithCredential(credential);

      // Đổi mật khẩu
      await user.updatePassword(newPassword);

      return (success: true, message: 'Đổi mật khẩu thành công');
    } on FirebaseAuthException catch (e) {
      if (e.code == 'wrong-password' || e.code == 'invalid-credential') {
        return (success: false, message: 'Mật khẩu hiện tại không đúng');
      } else if (e.code == 'weak-password') {
        return (success: false, message: 'Mật khẩu mới quá yếu (tối thiểu 6 ký tự)');
      }
      return (success: false, message: 'Lỗi: ${e.message}');
    } catch (e) {
      return (success: false, message: 'Lỗi: $e');
    }
  }

  // ===== ĐỔI TÊN HIỂN THỊ =====
  Future<({bool success, String message})> changeDisplayName(
      String newName) async {
    try {
      final uid = _auth.currentUser?.uid;
      if (uid == null) {
        return (success: false, message: 'Chưa đăng nhập');
      }

      if (newName.trim().isEmpty) {
        return (success: false, message: 'Tên không được để trống');
      }

      await _firestore.collection('users').doc(uid).update({
        'displayName': newName.trim(),
        'displayNameLower': newName.trim().toLowerCase(),
      });

      return (success: true, message: 'Đã đổi tên hiển thị');
    } catch (e) {
      return (success: false, message: 'Lỗi: $e');
    }
  }
}
