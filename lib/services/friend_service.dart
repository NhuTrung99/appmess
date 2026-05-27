// ============================================================
// friend_service.dart - Dịch vụ quản lý bạn bè & thông báo
// ------------------------------------------------------------
// Xử lý tìm kiếm bạn, gửi/chấp nhận/từ chối lời mời,
// và đếm badge thông báo.
//
// Cấu trúc Firestore chính:
// - Collection "users"           → thông tin user
// - Collection "friend_requests" → lời mời kết bạn (pending/accepted/rejected)
// - Collection "friends"         → quan hệ bạn bè (2 chiều: A→B và B→A)
// - Collection "notifications"   → thông báo ("đã chấp nhận kết bạn")
//
// QUAN TRỌNG - Tìm kiếm full-text:
// Firestore không hỗ trợ tìm "chứa" (contains) trực tiếp.
// Giải pháp: Lấy toàn bộ user rồi lọc phía client (client-side filter).
// Phù hợp với ứng dụng nhỏ; nếu nhiều user cần dùng Algolia/ElasticSearch.
// ============================================================

import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import '../models/user_model.dart';

class FriendService {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instanceFor(
    app: Firebase.app(),
    databaseId: 'appmess',
  );

  String get _myUid => _auth.currentUser!.uid;

  // Tìm user theo username hoặc displayName (tìm toàn bộ, không chỉ prefix)
  // Loại trừ user đã bị chặn hoặc đã chặn mình
  Future<List<UserModel>> searchUsers(String query) async {
    if (query.trim().isEmpty) return [];

    final queryLower = query.toLowerCase();

    // Lấy danh sách chặn (cả 2 chiều)
    final blockedIds = await getMyBlockedIds();
    final blockedByIds = await getBlockedByIds();
    final excludeIds = {...blockedIds, ...blockedByIds};

    // Lấy tất cả user rồi lọc client-side để tìm "contains"
    final allUsers = await _firestore.collection('users').get();

    return allUsers.docs
        .where((doc) {
          if (doc.id == _myUid) return false;
          if (excludeIds.contains(doc.id)) return false;
          final data = doc.data();
          final username = (data['usernameLower'] ?? '').toString();
          final displayName = (data['displayNameLower'] ?? '').toString();
          return username.contains(queryLower) ||
              displayName.contains(queryLower);
        })
        .map((doc) => UserModel.fromJson(doc.data()))
        .toList();
  }

  // Gửi lời mời kết bạn
  Future<({bool success, String message})> sendFriendRequest(String toUid) async {
    try {
      // Kiểm tra block
      if (await isBlocked(toUid) || await isBlockedByUser(toUid)) {
        return (success: false, message: 'Không thể gửi lời mời');
      }

      // Kiểm tra đã là bạn chưa
      final friendDoc = await _firestore
          .collection('friends')
          .doc('${_myUid}_$toUid')
          .get();
      if (friendDoc.exists) {
        return (success: false, message: 'Đã là bạn bè');
      }

      // Kiểm tra đã gửi chưa
      final existing = await _firestore
          .collection('friend_requests')
          .where('fromUid', isEqualTo: _myUid)
          .where('toUid', isEqualTo: toUid)
          .where('status', isEqualTo: 'pending')
          .get();

      if (existing.docs.isNotEmpty) {
        return (success: false, message: 'Đã gửi lời mời trước đó');
      }

      // Kiểm tra người kia đã gửi lời mời cho mình chưa → tự động chấp nhận
      final reverseRequest = await _firestore
          .collection('friend_requests')
          .where('fromUid', isEqualTo: toUid)
          .where('toUid', isEqualTo: _myUid)
          .where('status', isEqualTo: 'pending')
          .get();

      if (reverseRequest.docs.isNotEmpty) {
        // Người kia đã gửi cho mình → chấp nhận luôn
        await acceptRequest(reverseRequest.docs.first.id, toUid);
        return (success: true, message: 'Đã tự động kết bạn thành công!');
      }

      await _firestore.collection('friend_requests').add({
        'fromUid': _myUid,
        'toUid': toUid,
        'status': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
      });

      return (success: true, message: 'Đã gửi lời mời kết bạn');
    } catch (e) {
      return (success: false, message: 'Lỗi: $e');
    }
  }

  // Lấy danh sách lời mời kết bạn đến mình
  Stream<QuerySnapshot> getIncomingRequests() {
    return _firestore
        .collection('friend_requests')
        .where('toUid', isEqualTo: _myUid)
        .where('status', isEqualTo: 'pending')
        .snapshots();
  }

  // ===== CHẤP NHẬN LỜI MỜI =====
  // Dùng batch write (đã lô viết) để thực hiện nhiều thao tác cùng lúc:
  // 1. Cập nhật request thành "accepted"
  // 2. Tạo quan hệ bạn bè 2 chiều (A→B và B→A)
  // 3. Tạo thông báo cho người gửi ("X đã chấp nhận kết bạn")
  // 4. Huỷ lời mời ngược (nếu cả 2 cùng gửi cho nhau)
  // Batch đảm bảo tất cả thành công hoặc tất cả thất bại (atomic)
  Future<void> acceptRequest(String requestId, String fromUid) async {
    final batch = _firestore.batch();

    // Cập nhật request
    batch.update(
      _firestore.collection('friend_requests').doc(requestId),
      {'status': 'accepted'},
    );

    // Xử lý lời mời ngược: nếu mình cũng đã gửi lời mời cho fromUid
    // thì cập nhật luôn thành accepted để không còn hiện pending
    final reverseRequests = await _firestore
        .collection('friend_requests')
        .where('fromUid', isEqualTo: _myUid)
        .where('toUid', isEqualTo: fromUid)
        .where('status', isEqualTo: 'pending')
        .get();
    for (final doc in reverseRequests.docs) {
      batch.update(doc.reference, {'status': 'accepted'});
    }

    // Tạo quan hệ bạn bè (2 chiều)
    batch.set(
      _firestore.collection('friends').doc('${_myUid}_$fromUid'),
      {
        'userId': _myUid,
        'friendId': fromUid,
        'createdAt': FieldValue.serverTimestamp(),
      },
    );
    batch.set(
      _firestore.collection('friends').doc('${fromUid}_$_myUid'),
      {
        'userId': fromUid,
        'friendId': _myUid,
        'createdAt': FieldValue.serverTimestamp(),
      },
    );

    // Lấy tên mình để thông báo cho người gửi
    final myDoc = await _firestore.collection('users').doc(_myUid).get();
    final myName = myDoc.data()?['displayName'] ?? 'Ai đó';

    // Tạo thông báo cho người gửi lời mời
    batch.set(
      _firestore.collection('notifications').doc(),
      {
        'toUid': fromUid,
        'message': '$myName đã chấp nhận kết bạn',
        'read': false,
        'createdAt': FieldValue.serverTimestamp(),
      },
    );

    await batch.commit();
  }

  // Từ chối lời mời
  Future<void> rejectRequest(String requestId) async {
    await _firestore
        .collection('friend_requests')
        .doc(requestId)
        .update({'status': 'rejected'});
  }

  // Stream đếm số lời mời pending
  Stream<int> getPendingRequestCount() {
    return _firestore
        .collection('friend_requests')
        .where('toUid', isEqualTo: _myUid)
        .where('status', isEqualTo: 'pending')
        .snapshots()
        .map((snap) => snap.docs.length);
  }

  // Stream thông báo chưa đọc
  Stream<QuerySnapshot> getUnreadNotifications() {
    return _firestore
        .collection('notifications')
        .where('toUid', isEqualTo: _myUid)
        .where('read', isEqualTo: false)
        .orderBy('createdAt', descending: true)
        .snapshots();
  }

  // Đánh dấu thông báo đã đọc
  Future<void> markNotificationRead(String notifId) async {
    await _firestore
        .collection('notifications')
        .doc(notifId)
        .update({'read': true});
  }

  // Lấy danh sách bạn bè (stream realtime)
  Stream<QuerySnapshot> getFriendsStream() {
    return _firestore
        .collection('friends')
        .where('userId', isEqualTo: _myUid)
        .snapshots();
  }

  // Lấy thông tin user theo uid
  Future<UserModel?> getUserById(String uid) async {
    final doc = await _firestore.collection('users').doc(uid).get();
    if (!doc.exists) return null;
    return UserModel.fromJson(doc.data()!);
  }

  // Lấy danh sách ID bạn bè
  Future<Set<String>> getMyFriendIds() async {
    final snap = await _firestore
        .collection('friends')
        .where('userId', isEqualTo: _myUid)
        .get();
    return snap.docs.map((d) => d.data()['friendId'] as String).toSet();
  }

  // Lấy danh sách ID đã gửi lời mời (pending)
  Future<Set<String>> getMySentPendingRequestIds() async {
    final snap = await _firestore
        .collection('friend_requests')
        .where('fromUid', isEqualTo: _myUid)
        .where('status', isEqualTo: 'pending')
        .get();
    return snap.docs.map((d) => d.data()['toUid'] as String).toSet();
  }

  // Đếm thông báo chưa đọc
  Stream<int> getUnreadNotificationCount() {
    return _firestore
        .collection('notifications')
        .where('toUid', isEqualTo: _myUid)
        .where('read', isEqualTo: false)
        .snapshots()
        .map((snap) => snap.docs.length);
  }

  // ===== TỔNG BADGE để hiển số trên icon =====
  // Kết hợp 2 stream (pending + notifications) thành 1 số duy nhất.
  // Dùng StreamController để gộp 2 luồng dữ liệu mà không cần
  // thư viện ngoài (rxdart).
  Stream<int> getTotalBadgeCount() {
    final controller = StreamController<int>();
    int pendingCount = 0;
    int notifCount = 0;

    final sub1 = getPendingRequestCount().listen((value) {
      pendingCount = value;
      controller.add(pendingCount + notifCount);
    });

    final sub2 = getUnreadNotificationCount().listen((value) {
      notifCount = value;
      controller.add(pendingCount + notifCount);
    });

    controller.onCancel = () {
      sub1.cancel();
      sub2.cancel();
    };

    return controller.stream;
  }

  // Đánh dấu tất cả thông báo đã đọc
  Future<void> markAllNotificationsRead() async {
    final snap = await _firestore
        .collection('notifications')
        .where('toUid', isEqualTo: _myUid)
        .where('read', isEqualTo: false)
        .get();
    final batch = _firestore.batch();
    for (final doc in snap.docs) {
      batch.update(doc.reference, {'read': true});
    }
    await batch.commit();
  }

  // ===== HỦY KẾT BẠN =====
  // Xóa quan hệ bạn bè 2 chiều (A→B và B→A)
  // + xóa tất cả friend_request cũ giữa 2 người để có thể kết bạn lại
  Future<void> unfriend(String friendUid) async {
    final batch = _firestore.batch();
    batch.delete(
      _firestore.collection('friends').doc('${_myUid}_$friendUid'),
    );
    batch.delete(
      _firestore.collection('friends').doc('${friendUid}_$_myUid'),
    );
    await batch.commit();

    // Xóa tất cả friend_request cũ giữa 2 người (cả 2 chiều)
    final myRequests = await _firestore
        .collection('friend_requests')
        .where('fromUid', isEqualTo: _myUid)
        .where('toUid', isEqualTo: friendUid)
        .get();
    final theirRequests = await _firestore
        .collection('friend_requests')
        .where('fromUid', isEqualTo: friendUid)
        .where('toUid', isEqualTo: _myUid)
        .get();

    final batch2 = _firestore.batch();
    for (final doc in myRequests.docs) {
      batch2.delete(doc.reference);
    }
    for (final doc in theirRequests.docs) {
      batch2.delete(doc.reference);
    }
    await batch2.commit();
  }

  // ===== BLOCK USER =====
  // Chặn user: tạo doc trong collection blocked_users
  // + tự động hủy kết bạn nếu đang là bạn
  // + hủy lời mời pending giữa 2 người
  Future<void> blockUser(String targetUid) async {
    final batch = _firestore.batch();

    // Thêm vào danh sách chặn
    batch.set(
      _firestore.collection('blocked_users').doc('${_myUid}_$targetUid'),
      {
        'blockerUid': _myUid,
        'blockedUid': targetUid,
        'createdAt': FieldValue.serverTimestamp(),
      },
    );

    // Xóa quan hệ bạn bè nếu có
    batch.delete(
      _firestore.collection('friends').doc('${_myUid}_$targetUid'),
    );
    batch.delete(
      _firestore.collection('friends').doc('${targetUid}_$_myUid'),
    );

    await batch.commit();

    // Hủy lời mời pending giữa 2 bên
    final myPending = await _firestore
        .collection('friend_requests')
        .where('fromUid', isEqualTo: _myUid)
        .where('toUid', isEqualTo: targetUid)
        .where('status', isEqualTo: 'pending')
        .get();
    final theirPending = await _firestore
        .collection('friend_requests')
        .where('fromUid', isEqualTo: targetUid)
        .where('toUid', isEqualTo: _myUid)
        .where('status', isEqualTo: 'pending')
        .get();

    final batch2 = _firestore.batch();
    for (final doc in myPending.docs) {
      batch2.update(doc.reference, {'status': 'rejected'});
    }
    for (final doc in theirPending.docs) {
      batch2.update(doc.reference, {'status': 'rejected'});
    }
    await batch2.commit();
  }

  // Bỏ chặn user
  Future<void> unblockUser(String targetUid) async {
    await _firestore
        .collection('blocked_users')
        .doc('${_myUid}_$targetUid')
        .delete();
  }

  // Kiểm tra mình có chặn user này không
  Future<bool> isBlocked(String targetUid) async {
    final doc = await _firestore
        .collection('blocked_users')
        .doc('${_myUid}_$targetUid')
        .get();
    return doc.exists;
  }

  // Kiểm tra user này có chặn mình không
  Future<bool> isBlockedByUser(String targetUid) async {
    final doc = await _firestore
        .collection('blocked_users')
        .doc('${targetUid}_$_myUid')
        .get();
    return doc.exists;
  }

  // Lấy danh sách UID mà mình đã chặn
  Future<Set<String>> getMyBlockedIds() async {
    final snap = await _firestore
        .collection('blocked_users')
        .where('blockerUid', isEqualTo: _myUid)
        .get();
    return snap.docs.map((d) => d.data()['blockedUid'] as String).toSet();
  }

  // Lấy danh sách UID đã chặn mình
  Future<Set<String>> getBlockedByIds() async {
    final snap = await _firestore
        .collection('blocked_users')
        .where('blockedUid', isEqualTo: _myUid)
        .get();
    return snap.docs.map((d) => d.data()['blockerUid'] as String).toSet();
  }

  // Stream danh sách blocked users
  Stream<QuerySnapshot> getBlockedUsersStream() {
    return _firestore
        .collection('blocked_users')
        .where('blockerUid', isEqualTo: _myUid)
        .snapshots();
  }

  // Stream theo dõi 1 document block cụ thể (realtime)
  Stream<DocumentSnapshot> getBlockDocStream(
      String blockerUid, String blockedUid) {
    return _firestore
        .collection('blocked_users')
        .doc('${blockerUid}_$blockedUid')
        .snapshots();
  }

  // ===== ONLINE / OFFLINE STATUS =====
  // Cập nhật trạng thái online
  Future<void> setOnlineStatus(bool isOnline) async {
    try {
      await _firestore.collection('users').doc(_myUid).update({
        'isOnline': isOnline,
        'lastSeen': FieldValue.serverTimestamp(),
      });
    } catch (_) {}
  }

  // Stream trạng thái online của 1 user
  Stream<DocumentSnapshot> getUserStatusStream(String uid) {
    return _firestore.collection('users').doc(uid).snapshots();
  }

  // Lấy gợi ý kết bạn (user mới, chưa là bạn, chưa bị chặn)
  Future<List<UserModel>> getSuggestions() async {
    // Lấy danh sách bạn bè hiện tại
    final friendsDocs = await _firestore
        .collection('friends')
        .where('userId', isEqualTo: _myUid)
        .get();
    final friendIds = friendsDocs.docs
        .map((d) => d.data()['friendId'] as String)
        .toSet();
    friendIds.add(_myUid);

    // Lấy lời mời đang pending
    final pendingOut = await _firestore
        .collection('friend_requests')
        .where('fromUid', isEqualTo: _myUid)
        .where('status', isEqualTo: 'pending')
        .get();
    final pendingIds = pendingOut.docs
        .map((d) => d.data()['toUid'] as String)
        .toSet();

    // Lấy danh sách chặn (cả 2 chiều)
    final blockedIds = await getMyBlockedIds();
    final blockedByIds = await getBlockedByIds();
    final excludeIds = {...friendIds, ...pendingIds, ...blockedIds, ...blockedByIds};

    // Lấy tất cả user
    final allUsers = await _firestore
        .collection('users')
        .orderBy('createdAt', descending: true)
        .limit(20)
        .get();

    return allUsers.docs
        .where((d) => !excludeIds.contains(d.id))
        .map((d) => UserModel.fromJson(d.data()))
        .toList();
  }
}
