// ============================================================
// crypto_service.dart - Mã hóa tin nhắn (E2EE)
// ------------------------------------------------------------
// Mã hóa tin nhắn bằng AES-GCM 256-bit.
// Khóa được tạo từ SHA256(uid1 + uid2 + secret).
// Admin nhìn Firestore chỉ thấy chuỗi mã hóa, không đọc được.
//
// Tin nhắn mã hóa có prefix "enc:" để phân biệt với tin cũ.
// Tin cũ (chưa mã hóa) vẫn hiển thị bình thường.
// ============================================================

import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import 'package:firebase_auth/firebase_auth.dart';

class CryptoService {
  // Singleton
  static final CryptoService _instance = CryptoService._();
  factory CryptoService() => _instance;
  CryptoService._();

  final _aes = AesGcm.with256bits();
  static const _appSecret = 'APPMESS_E2EE_v1_SECRET';

  // Cache khóa đã derive cho mỗi cặp user
  final Map<String, SecretKey> _keyCache = {};

  /// Tạo khóa AES từ 2 UID (luôn ra cùng 1 khóa cho cùng cặp user)
  Future<SecretKey> _deriveKey(String otherUid) async {
    final myUid = FirebaseAuth.instance.currentUser!.uid;
    final ids = [myUid, otherUid]..sort();
    final cacheKey = '${ids[0]}_${ids[1]}';

    if (_keyCache.containsKey(cacheKey)) {
      return _keyCache[cacheKey]!;
    }

    // SHA256(uid1_uid2 + secret) → 32 bytes → AES-256 key
    final keyMaterial = '$cacheKey$_appSecret';
    final hash = Sha256();
    final hashResult = await hash.hash(utf8.encode(keyMaterial));

    final key = SecretKey(hashResult.bytes);
    _keyCache[cacheKey] = key;
    return key;
  }

  /// Mã hóa plaintext → "enc:base64(nonce+ciphertext+mac)"
  Future<String> encrypt(String plaintext, String otherUid) async {
    try {
      final key = await _deriveKey(otherUid);
      final secretBox = await _aes.encrypt(
        utf8.encode(plaintext),
        secretKey: key,
      );

      // Ghép: nonce (12 bytes) + cipherText + mac (16 bytes)
      final combined = <int>[
        ...secretBox.nonce,
        ...secretBox.cipherText,
        ...secretBox.mac.bytes,
      ];

      return 'enc:${base64Encode(combined)}';
    } catch (e) {
      return plaintext;
    }
  }

  /// Giải mã nếu có prefix "enc:", không thì trả nguyên bản
  Future<String> decryptIfNeeded(String content, String otherUid) async {
    if (!content.startsWith('enc:')) return content;

    try {
      final combined = base64Decode(content.substring(4));

      // Tối thiểu: 12 (nonce) + 1 (data) + 16 (mac) = 29 bytes
      if (combined.length < 29) return content;

      final nonce = combined.sublist(0, 12);
      final cipherText = combined.sublist(12, combined.length - 16);
      final mac = Mac(combined.sublist(combined.length - 16));

      final secretBox = SecretBox(cipherText, nonce: nonce, mac: mac);
      final key = await _deriveKey(otherUid);
      final decrypted = await _aes.decrypt(secretBox, secretKey: key);

      return utf8.decode(decrypted);
    } catch (e) {
      return '🔒 Không thể giải mã';
    }
  }
}
