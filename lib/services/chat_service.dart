// ============================================================
// chat_service.dart - Dịch vụ nhắn tin 1-1 (realtime)
// ------------------------------------------------------------
// Quản lý cuộc hội thoại 1-1, gửi tin nhắn và lắng nghe
// tin nhắn mới theo thời gian thực bằng Stream.
//
// Cấu trúc Firestore:
// - conversations/{id}              → thông tin cuộc hội thoại
//   - memberIds: [uidA, uidB]       → danh sách thành viên
//   - lastMessage: "Xin chào"       → tin nhắn cuối hiển ngoài list
//   - messages/{msgId}              → subcollection chứa tin nhắn
//
// THIẾ̀T KẾ́ CONVERSATION ID:
// Sắp xếp 2 UID theo thứ tự alphabet rồi nối: "uid1_uid2".
// Đảm bảo dù A tạo hay B tạo đều ra cùng g 1 ID.
// ============================================================

import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'crypto_service.dart';

class ChatService {
  final FirebaseAuth _auth = FirebaseAuth.instance;

  // Kết nối Firestore với database tên "appmess" (custom)
  final FirebaseFirestore _firestore = FirebaseFirestore.instanceFor(
    app: Firebase.app(),
    databaseId: 'appmess',
  );

  final FirebaseStorage _storage = FirebaseStorage.instance;

  static const int maxFileSizeBytes = 25 * 1024 * 1024; // 25MB

  String get _myUid => _auth.currentUser!.uid;

  // Tạo hoặc lấy conversation giữa 2 user
  Future<String> getOrCreateConversation(String otherUid) async {
    // Tạo id cố định cho cặp user (sắp xếp để luôn trùng nhau)
    final ids = [_myUid, otherUid]..sort();
    final conversationId = '${ids[0]}_${ids[1]}';

    final doc = await _firestore
        .collection('conversations')
        .doc(conversationId)
        .get();

    if (!doc.exists) {
      await _firestore.collection('conversations').doc(conversationId).set({
        'memberIds': ids,
        'lastMessage': '',
        'lastMessageAt': FieldValue.serverTimestamp(),
        'createdAt': FieldValue.serverTimestamp(),
      });
    }

    return conversationId;
  }

  final _crypto = CryptoService();

  // ===== GỬI TIN NHẮN =====
  // Dùng batch write: vừa thêm message vào subcollection,
  // vừa cập nhật lastMessage của conversation (hiển ngoài danh sách).
  // Batch đảm bảo 2 thao tác này thành công cùng lúc.
  // Tin nhắn được mã hóa E2EE trước khi lưu vào Firestore.
  Future<void> sendMessage(String conversationId, String content, {required String otherUid}) async {
    if (content.trim().isEmpty) return;

    // Mã hóa nội dung tin nhắn
    final encryptedContent = await _crypto.encrypt(content.trim(), otherUid);

    final batch = _firestore.batch();

    // Thêm message
    final msgRef = _firestore
        .collection('conversations')
        .doc(conversationId)
        .collection('messages')
        .doc();

    batch.set(msgRef, {
      'messageId': msgRef.id,
      'senderId': _myUid,
      'type': 'text',
      'content': encryptedContent,
      'createdAt': FieldValue.serverTimestamp(),
      'status': 'sent',
    });

    // Cập nhật last message (cũng mã hóa)
    batch.update(
      _firestore.collection('conversations').doc(conversationId),
      {
        'lastMessage': encryptedContent,
        'lastMessageAt': FieldValue.serverTimestamp(),
      },
    );

    await batch.commit();
  }

  // ===== STREAM TIN NHẮN REALTIME =====
  // Trả về Stream (luồng dữ liệu liên tục) — mỗi khi có tin mới
  // trên Firestore, UI tự động cập nhật nhờ StreamBuilder.
  Stream<QuerySnapshot> getMessages(String conversationId) {
    return _firestore
        .collection('conversations')
        .doc(conversationId)
        .collection('messages')
        .orderBy('createdAt', descending: false)
        .snapshots();
  }

  // Stream danh sách conversations của mình
  Stream<QuerySnapshot> getMyConversations() {
    return _firestore
        .collection('conversations')
        .where('memberIds', arrayContains: _myUid)
        .orderBy('lastMessageAt', descending: true)
        .snapshots();
  }

  // ===== GỬI ẢNH / FILE =====
  // Upload file lên Firebase Storage → lưu URL vào tin nhắn
  // type: 'image' hoặc 'file'
  // Giới hạn 25MB
  Future<({bool success, String message})> sendFileMessage({
    required String conversationId,
    required File file,
    required String fileName,
    required String type, // 'image' hoặc 'file'
    required String otherUid,
  }) async {
    try {
      // Kiểm tra kích thước
      final fileSize = await file.length();
      if (fileSize > maxFileSizeBytes) {
        return (
          success: false,
          message: 'File quá lớn (tối đa 25MB)',
        );
      }

      // Upload lên Storage
      final ext = fileName.contains('.') ? fileName.split('.').last : '';
      final storagePath =
          'chat_files/$conversationId/${DateTime.now().millisecondsSinceEpoch}_$fileName';
      final ref = _storage.ref().child(storagePath);

      final uploadTask = ref.putFile(file);
      final snapshot = await uploadTask;
      final downloadUrl = await snapshot.ref.getDownloadURL();

      // Tạo message trong Firestore
      final batch = _firestore.batch();

      final msgRef = _firestore
          .collection('conversations')
          .doc(conversationId)
          .collection('messages')
          .doc();

      batch.set(msgRef, {
        'messageId': msgRef.id,
        'senderId': _myUid,
        'type': type,
        'content': downloadUrl,
        'fileName': fileName,
        'fileSize': fileSize,
        'fileExt': ext,
        'createdAt': FieldValue.serverTimestamp(),
        'status': 'sent',
      });

      // Cập nhật last message (mã hóa)
      final lastMsgText = type == 'image' ? '📷 Hình ảnh' : '📎 $fileName';
      final encryptedLastMsg = await _crypto.encrypt(lastMsgText, otherUid);
      batch.update(
        _firestore.collection('conversations').doc(conversationId),
        {
          'lastMessage': encryptedLastMsg,
          'lastMessageAt': FieldValue.serverTimestamp(),
        },
      );

      await batch.commit();

      return (success: true, message: 'Đã gửi');
    } catch (e) {
      return (success: false, message: 'Lỗi gửi file: $e');
    }
  }
}
