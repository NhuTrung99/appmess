// ============================================================
// friend_requests_screen.dart - Lời mời kết bạn & Thông báo
// ------------------------------------------------------------
// Gồm 2 phần:
// 1. Thông báo: "A đã chấp nhận kết bạn" (xanh lá)
// 2. Lời mời: chấp nhận (✓) hoặc từ chối (✗)
//
// Điểm đặc biệt: Khi rời màn hình (dispose), tự động
// đánh dấu tất cả thông báo là "đã đọc" → lần sau không
// hiện lại. (Xem 1 lần rồi biến mất.)
// ============================================================

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/user_model.dart';
import '../services/friend_service.dart';

class FriendRequestsScreen extends StatefulWidget {
  const FriendRequestsScreen({super.key});

  @override
  State<FriendRequestsScreen> createState() => _FriendRequestsScreenState();
}

class _FriendRequestsScreenState extends State<FriendRequestsScreen> {
  final _friendService = FriendService();

  @override
  void dispose() {
    // Khi rời khỏi màn hình, đánh dấu tất cả thông báo đã đọc
    _friendService.markAllNotificationsRead();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Lời mời kết bạn'),
        backgroundColor: const Color(0xFF0088CC),
        foregroundColor: Colors.white,
      ),
      body: ListView(
        children: [
          // ===== Phần thông báo (đã chấp nhận kết bạn, v.v.) =====
          StreamBuilder<QuerySnapshot>(
            stream: _friendService.getUnreadNotifications(),
            builder: (context, snapshot) {
              final notifs = snapshot.data?.docs ?? [];
              if (notifs.isEmpty) return const SizedBox.shrink();

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: Text(
                      'Thông báo',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF0088CC),
                      ),
                    ),
                  ),
                  ...notifs.map((doc) {
                    final data = doc.data() as Map<String, dynamic>;
                    final message = data['message'] ?? '';
                    return ListTile(
                      leading: const CircleAvatar(
                        backgroundColor: Colors.green,
                        child: Icon(Icons.check, color: Colors.white),
                      ),
                      title: Text(message),
                      dense: true,
                    );
                  }),
                  const Divider(),
                ],
              );
            },
          ),

          // ===== Phần lời mời kết bạn pending =====
          StreamBuilder<QuerySnapshot>(
            stream: _friendService.getIncomingRequests(),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                );
              }

              final requests = snapshot.data?.docs ?? [];

              if (requests.isEmpty) {
                // Nếu cũng không có thông báo ở trên thì hiện empty state
                return StreamBuilder<QuerySnapshot>(
                  stream: _friendService.getUnreadNotifications(),
                  builder: (context, notifSnap) {
                    final hasNotifs =
                        (notifSnap.data?.docs ?? []).isNotEmpty;
                    if (hasNotifs) {
                      // Có thông báo ở trên, chỉ hiện text nhỏ
                      return Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          'Không có lời mời kết bạn nào',
                          style: TextStyle(color: Colors.grey[500]),
                          textAlign: TextAlign.center,
                        ),
                      );
                    }
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 80),
                        child: Column(
                          children: [
                            Icon(Icons.person_add_disabled,
                                size: 80, color: Colors.grey[300]),
                            const SizedBox(height: 16),
                            Text(
                              'Không có lời mời kết bạn nào',
                              style: TextStyle(
                                  fontSize: 16, color: Colors.grey[500]),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: Text(
                      'Lời mời kết bạn',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF0088CC),
                      ),
                    ),
                  ),
                  ...requests.map((request) {
                    final data = request.data() as Map<String, dynamic>;
                    final fromUid = data['fromUid'] as String;

                    return FutureBuilder<UserModel?>(
                      future: _friendService.getUserById(fromUid),
                      builder: (context, userSnapshot) {
                        if (!userSnapshot.hasData) {
                          return const ListTile(
                            leading:
                                CircleAvatar(child: Icon(Icons.person)),
                            title: Text('Đang tải...'),
                          );
                        }

                        final user = userSnapshot.data!;
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundColor: const Color(0xFF0088CC),
                            child: Text(
                              user.displayName.isNotEmpty
                                  ? user.displayName[0].toUpperCase()
                                  : '?',
                              style:
                                  const TextStyle(color: Colors.white),
                            ),
                          ),
                          title: Text(user.displayName),
                          subtitle: Text('@${user.username}'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.check_circle,
                                    color: Colors.green, size: 32),
                                onPressed: () async {
                                  await _friendService.acceptRequest(
                                      request.id, fromUid);
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context)
                                        .showSnackBar(
                                      SnackBar(
                                        content: Text(
                                            'Đã chấp nhận ${user.displayName}'),
                                        backgroundColor: Colors.green,
                                      ),
                                    );
                                  }
                                },
                              ),
                              IconButton(
                                icon: const Icon(Icons.cancel,
                                    color: Colors.red, size: 32),
                                onPressed: () async {
                                  await _friendService
                                      .rejectRequest(request.id);
                                },
                              ),
                            ],
                          ),
                        );
                      },
                    );
                  }),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
