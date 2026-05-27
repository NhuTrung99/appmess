// ============================================================
// home_screen.dart - Màn hình chính với 4 tab
// ------------------------------------------------------------
// Đây là màn hình trung tâm của ứng dụng:
// - Tab 1: Tin nhắn — danh sách cuộc hội thoại
// - Tab 2: Bạn bè  — danh sách bạn + lời mời kết bạn
// - Tab 3: Khám phá — gợi ý kết bạn mới
// - Tab 4: Cá nhân  — thông tin & đăng xuất
//
// Badge (đấu chấm đỏ số) trên tab Bạn bè:
// = Số lời mời pending + số thông báo chưa đọc.
// Dùng StreamBuilder để tự động cập nhật realtime.
// ============================================================

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/user_model.dart';
import '../services/auth_service.dart';
import '../services/friend_service.dart';
import '../services/chat_service.dart';
import '../services/crypto_service.dart';
import 'login_screen.dart';
import 'search_users_screen.dart';
import 'friend_requests_screen.dart';
import 'chat_detail_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _currentIndex = 0;
  final _authService = AuthService();
  final _friendService = FriendService();
  final _chatService = ChatService();
  UserModel? _currentUser;

  @override
  void initState() {
    super.initState();
    _loadUser();
  }

  Future<void> _loadUser() async {
    final user = await _authService.getCurrentUser();
    setState(() => _currentUser = user);
  }

  Future<void> _logout() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Đăng xuất'),
        content: const Text('Bạn có muốn đăng xuất không?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Không')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Đăng xuất',
                  style: TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (confirm != true) return;
    await _authService.logout();
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      _buildChatsTab(),
      _buildContactsTab(),
      _buildDiscoverTab(),
      _buildProfileTab(),
    ];

    return Scaffold(
      body: pages[_currentIndex],
      bottomNavigationBar: StreamBuilder<int>(
        stream: _friendService.getTotalBadgeCount(),
        builder: (context, badgeSnap) {
          final count = badgeSnap.data ?? 0;
          return BottomNavigationBar(
            currentIndex: _currentIndex,
            onTap: (i) => setState(() => _currentIndex = i),
            type: BottomNavigationBarType.fixed,
            selectedItemColor: const Color(0xFF0088CC),
            unselectedItemColor: Colors.grey,
            items: [
              const BottomNavigationBarItem(
                icon: Icon(Icons.chat_bubble_outline),
                activeIcon: Icon(Icons.chat_bubble),
                label: 'Tin nhắn',
              ),
              BottomNavigationBarItem(
                icon: _buildBadgeIcon(
                    Icons.people_outline, count),
                activeIcon: _buildBadgeIcon(
                    Icons.people, count),
                label: 'Bạn bè',
              ),
              const BottomNavigationBarItem(
                icon: Icon(Icons.explore_outlined),
                activeIcon: Icon(Icons.explore),
                label: 'Khám phá',
              ),
              const BottomNavigationBarItem(
                icon: Icon(Icons.person_outline),
                activeIcon: Icon(Icons.person),
                label: 'Cá nhân',
              ),
            ],
          );
        },
      ),
    );
  }

  // ===== Badge icon helper =====
  Widget _buildBadgeIcon(IconData icon, int count) {
    if (count == 0) return Icon(icon);
    final label = count > 99 ? '99+' : '$count';
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Icon(icon),
        Positioned(
          right: -8,
          top: -4,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(
              color: Colors.red,
              borderRadius: BorderRadius.circular(10),
            ),
            constraints: const BoxConstraints(minWidth: 16, minHeight: 14),
            child: Text(
              label,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ],
    );
  }

  // ===== Tab Tin nhắn =====
  Widget _buildChatsTab() {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tin nhắn',
            style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: const Color(0xFF0088CC),
        foregroundColor: Colors.white,
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: _chatService.getMyConversations(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          final convos = snapshot.data?.docs ?? [];

          if (convos.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.chat_bubble_outline,
                      size: 80, color: Colors.grey[300]),
                  const SizedBox(height: 16),
                  Text('Chưa có tin nhắn nào',
                      style:
                          TextStyle(fontSize: 16, color: Colors.grey[500])),
                  const SizedBox(height: 8),
                  Text('Hãy kết bạn và bắt đầu trò chuyện!',
                      style:
                          TextStyle(fontSize: 13, color: Colors.grey[400])),
                ],
              ),
            );
          }

          return ListView.builder(
            itemCount: convos.length,
            itemBuilder: (context, index) {
              final data = convos[index].data() as Map<String, dynamic>;
              final memberIds =
                  List<String>.from(data['memberIds'] ?? []);
              final otherUid = memberIds.firstWhere(
                (id) => id != _currentUser?.id,
                orElse: () => '',
              );
              final lastMsg = data['lastMessage'] ?? '';
              final lastAt = data['lastMessageAt'] as Timestamp?;
              final timeStr = lastAt != null
                  ? '${lastAt.toDate().hour.toString().padLeft(2, '0')}:${lastAt.toDate().minute.toString().padLeft(2, '0')}'
                  : '';

              return FutureBuilder<UserModel?>(
                future: _friendService.getUserById(otherUid),
                builder: (context, userSnap) {
                  final friend = userSnap.data;
                  final name = friend?.displayName ?? 'Người dùng';

                  return ListTile(
                    leading: CircleAvatar(
                      backgroundColor: const Color(0xFF0088CC),
                      child: Text(
                        name.isNotEmpty ? name[0].toUpperCase() : '?',
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                    title: Text(name,
                        style:
                            const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: FutureBuilder<String>(
                      future: CryptoService().decryptIfNeeded(lastMsg, otherUid),
                      builder: (context, decryptSnap) {
                        final displayMsg = decryptSnap.data ??
                            (lastMsg.startsWith('enc:')
                                ? '🔒 Tin nhắn mã hóa'
                                : lastMsg);
                        return Text(
                          displayMsg,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        );
                      },
                    ),
                    trailing: Text(timeStr,
                        style: TextStyle(
                            fontSize: 12, color: Colors.grey[500])),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ChatDetailScreen(
                            conversationId: convos[index].id,
                            friendName: name,
                            friendUid: otherUid,
                          ),
                        ),
                      );
                    },
                  );
                },
              );
            },
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: const Color(0xFF0088CC),
        child: const Icon(Icons.edit, color: Colors.white),
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) => const SearchUsersScreen()),
          );
        },
      ),
    );
  }

  // ===== Tab Bạn bè =====
  Widget _buildContactsTab() {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bạn bè',
            style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: const Color(0xFF0088CC),
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.person_add),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => const SearchUsersScreen()),
              );
            },
          ),
          StreamBuilder<int>(
            stream: _friendService.getTotalBadgeCount(),
            builder: (context, snap) {
              final count = snap.data ?? 0;
              return IconButton(
                icon: _buildBadgeIcon(Icons.mail_outline, count),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const FriendRequestsScreen()),
                  );
                },
              );
            },
          ),
        ],
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: _friendService.getFriendsStream(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          final friends = snapshot.data?.docs ?? [];

          if (friends.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.people_outline,
                      size: 80, color: Colors.grey[300]),
                  const SizedBox(height: 16),
                  Text('Chưa có bạn bè nào',
                      style:
                          TextStyle(fontSize: 16, color: Colors.grey[500])),
                  const SizedBox(height: 16),
                  ElevatedButton.icon(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const SearchUsersScreen()),
                      );
                    },
                    icon: const Icon(Icons.search),
                    label: const Text('Tìm bạn bè'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0088CC),
                      foregroundColor: Colors.white,
                    ),
                  ),
                ],
              ),
            );
          }

          return ListView.builder(
            itemCount: friends.length,
            itemBuilder: (context, index) {
              final data = friends[index].data() as Map<String, dynamic>;
              final friendId = data['friendId'] as String;

              return FutureBuilder<UserModel?>(
                future: _friendService.getUserById(friendId),
                builder: (context, userSnap) {
                  if (!userSnap.hasData) {
                    return const ListTile(
                      leading: CircleAvatar(child: Icon(Icons.person)),
                      title: Text('Đang tải...'),
                    );
                  }
                  final friend = userSnap.data!;
                  return ListTile(
                    leading: StreamBuilder<DocumentSnapshot>(
                      stream: _friendService.getUserStatusStream(friendId),
                      builder: (context, statusSnap) {
                        final statusData = statusSnap.data?.data()
                            as Map<String, dynamic>?;
                        final isOnline =
                            statusData?['isOnline'] == true;
                        return Stack(
                          children: [
                            CircleAvatar(
                              backgroundColor: const Color(0xFF0088CC),
                              child: Text(
                                friend.displayName.isNotEmpty
                                    ? friend.displayName[0].toUpperCase()
                                    : '?',
                                style:
                                    const TextStyle(color: Colors.white),
                              ),
                            ),
                            Positioned(
                              right: 0,
                              bottom: 0,
                              child: Container(
                                width: 12,
                                height: 12,
                                decoration: BoxDecoration(
                                  color: isOnline
                                      ? Colors.green
                                      : Colors.grey,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                      color: Colors.white, width: 2),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    title: Text(friend.displayName),
                    subtitle: StreamBuilder<DocumentSnapshot>(
                      stream: _friendService.getUserStatusStream(friendId),
                      builder: (context, statusSnap) {
                        final statusData = statusSnap.data?.data()
                            as Map<String, dynamic>?;
                        final isOnline =
                            statusData?['isOnline'] == true;
                        if (isOnline) {
                          return Text('Đang hoạt động',
                              style: TextStyle(
                                  color: Colors.green[700], fontSize: 12));
                        }
                        final lastSeen = statusData?['lastSeen']
                            as Timestamp?;
                        if (lastSeen != null) {
                          final diff = DateTime.now()
                              .difference(lastSeen.toDate());
                          String timeAgo;
                          if (diff.inMinutes < 1) {
                            timeAgo = 'Vừa xong';
                          } else if (diff.inMinutes < 60) {
                            timeAgo = '${diff.inMinutes} phút trước';
                          } else if (diff.inHours < 24) {
                            timeAgo = '${diff.inHours} giờ trước';
                          } else {
                            timeAgo = '${diff.inDays} ngày trước';
                          }
                          return Text('Hoạt động $timeAgo',
                              style: TextStyle(
                                  color: Colors.grey[500], fontSize: 12));
                        }
                        return Text('@${friend.username}',
                            style: TextStyle(
                                color: Colors.grey[500], fontSize: 12));
                      },
                    ),
                    trailing: PopupMenuButton<String>(
                      icon: const Icon(Icons.more_vert),
                      onSelected: (value) async {
                        if (value == 'chat') {
                          final convoId = await _chatService
                              .getOrCreateConversation(friend.id);
                          if (!context.mounted) return;
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ChatDetailScreen(
                                conversationId: convoId,
                                friendName: friend.displayName,
                                friendUid: friend.id,
                              ),
                            ),
                          );
                        } else if (value == 'unfriend') {
                          final confirm = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('Hủy kết bạn'),
                              content: Text(
                                  'Bạn muốn hủy kết bạn với ${friend.displayName}?'),
                              actions: [
                                TextButton(
                                    onPressed: () =>
                                        Navigator.pop(ctx, false),
                                    child: const Text('Không')),
                                TextButton(
                                    onPressed: () =>
                                        Navigator.pop(ctx, true),
                                    child: const Text('Hủy kết bạn',
                                        style: TextStyle(
                                            color: Colors.red))),
                              ],
                            ),
                          );
                          if (confirm == true) {
                            await _friendService.unfriend(friend.id);
                          }
                        } else if (value == 'block') {
                          final confirm = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('Chặn người dùng'),
                              content: Text(
                                  'Chặn ${friend.displayName}? Họ sẽ không thể liên lạc với bạn.'),
                              actions: [
                                TextButton(
                                    onPressed: () =>
                                        Navigator.pop(ctx, false),
                                    child: const Text('Không')),
                                TextButton(
                                    onPressed: () =>
                                        Navigator.pop(ctx, true),
                                    child: const Text('Chặn',
                                        style: TextStyle(
                                            color: Colors.red))),
                              ],
                            ),
                          );
                          if (confirm == true) {
                            await _friendService.blockUser(friend.id);
                          }
                        }
                      },
                      itemBuilder: (context) => [
                        const PopupMenuItem(
                          value: 'chat',
                          child: ListTile(
                            leading: Icon(Icons.chat_bubble_outline,
                                color: Color(0xFF0088CC)),
                            title: Text('Nhắn tin'),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'unfriend',
                          child: ListTile(
                            leading: Icon(Icons.person_remove,
                                color: Colors.orange),
                            title: Text('Hủy kết bạn'),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'block',
                          child: ListTile(
                            leading:
                                Icon(Icons.block, color: Colors.red),
                            title: Text('Chặn'),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }

  // ===== Tab Khám phá =====
  Widget _buildDiscoverTab() {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Khám phá',
            style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: const Color(0xFF0088CC),
        foregroundColor: Colors.white,
      ),
      body: FutureBuilder<List<UserModel>>(
        future: _friendService.getSuggestions(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          final suggestions = snapshot.data ?? [];

          if (suggestions.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.explore_outlined,
                      size: 80, color: Colors.grey[300]),
                  const SizedBox(height: 16),
                  Text('Không có gợi ý mới',
                      style:
                          TextStyle(fontSize: 16, color: Colors.grey[500])),
                ],
              ),
            );
          }

          return RefreshIndicator(
            onRefresh: () async => setState(() {}),
            child: ListView.builder(
              itemCount: suggestions.length,
              itemBuilder: (context, index) {
                final user = suggestions[index];
                return ListTile(
                  leading: CircleAvatar(
                    backgroundColor: const Color(0xFF0088CC),
                    child: Text(
                      user.displayName.isNotEmpty
                          ? user.displayName[0].toUpperCase()
                          : '?',
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                  title: Text(user.displayName),
                  subtitle: Text('@${user.username}'),
                  trailing: ElevatedButton(
                    onPressed: () async {
                      final result =
                          await _friendService.sendFriendRequest(user.id);
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(result.message),
                          backgroundColor:
                              result.success ? Colors.green : Colors.orange,
                        ),
                      );
                      if (result.success) setState(() {});
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0088CC),
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('Kết bạn'),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }

  // ===== Tab Cá nhân =====
  Widget _buildProfileTab() {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Cá nhân',
            style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: const Color(0xFF0088CC),
        foregroundColor: Colors.white,
      ),
      body: _currentUser == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                const SizedBox(height: 32),
                Center(
                  child: CircleAvatar(
                    radius: 50,
                    backgroundColor: const Color(0xFF0088CC),
                    child: Text(
                      _currentUser!.displayName.isNotEmpty
                          ? _currentUser!.displayName[0].toUpperCase()
                          : '?',
                      style: const TextStyle(
                        fontSize: 40,
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Center(
                  child: Text(
                    _currentUser!.displayName,
                    style: const TextStyle(
                        fontSize: 22, fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(height: 4),
                Center(
                  child: Text(
                    '@${_currentUser!.username}',
                    style: TextStyle(fontSize: 15, color: Colors.grey[600]),
                  ),
                ),
                const SizedBox(height: 32),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.person_outline,
                      color: Color(0xFF0088CC)),
                  title: const Text('Tên hiển thị'),
                  subtitle: Text(_currentUser!.displayName),
                  trailing: const Icon(Icons.edit, size: 18, color: Colors.grey),
                  onTap: () => _showChangeDisplayNameDialog(),
                ),
                ListTile(
                  leading: const Icon(Icons.alternate_email,
                      color: Color(0xFF0088CC)),
                  title: const Text('Tên đăng nhập'),
                  subtitle: Text(_currentUser!.username),
                ),
                ListTile(
                  leading: const Icon(Icons.email_outlined,
                      color: Color(0xFF0088CC)),
                  title: const Text('Email'),
                  subtitle: Text(
                    _currentUser!.email.isNotEmpty
                        ? _currentUser!.email
                        : 'Chưa có email',
                    style: TextStyle(
                      color: _currentUser!.email.isNotEmpty
                          ? null
                          : Colors.grey,
                      fontStyle: _currentUser!.email.isNotEmpty
                          ? FontStyle.normal
                          : FontStyle.italic,
                    ),
                  ),
                  trailing: const Icon(Icons.edit, size: 18, color: Colors.grey),
                  onTap: () => _showUpdateEmailDialog(),
                ),
                ListTile(
                  leading: const Icon(Icons.lock_outline,
                      color: Color(0xFF0088CC)),
                  title: const Text('Đổi mật khẩu'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _showChangePasswordDialog(),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.logout, color: Colors.red),
                  title: const Text('Đăng xuất',
                      style: TextStyle(color: Colors.red)),
                  onTap: _logout,
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.block, color: Colors.grey),
                  title: const Text('Danh sách chặn'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _showBlockedUsers(),
                ),
              ],
            ),
    );
  }

  Future<void> _showChangeDisplayNameDialog() async {
    final controller = TextEditingController(
        text: _currentUser?.displayName ?? '');
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Đổi tên hiển thị'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Nhập tên mới',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Hủy')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, controller.text),
              child: const Text('Lưu')),
        ],
      ),
    );
    if (result == null || result.trim().isEmpty) return;

    final res = await _authService.changeDisplayName(result.trim());
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(res.message),
        backgroundColor: res.success ? Colors.green : Colors.red,
      ),
    );
    if (res.success) {
      _loadUser(); // Reload user info
    }
  }

  Future<void> _showUpdateEmailDialog() async {
    final emailController = TextEditingController(
        text: _currentUser?.email ?? '');
    final passwordController = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cập nhật email'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: emailController,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'Email mới',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: passwordController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Mật khẩu hiện tại',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Bạn sẽ nhận link xác nhận qua email mới.',
              style: TextStyle(fontSize: 12, color: Colors.grey[600]),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Hủy')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Cập nhật')),
        ],
      ),
    );
    if (confirmed != true) return;

    final email = emailController.text.trim();
    final password = passwordController.text;
    if (email.isEmpty || password.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Vui lòng nhập đầy đủ email và mật khẩu'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final res = await _authService.updateEmail(
      newEmail: email,
      currentPassword: password,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(res.message),
        backgroundColor: res.success ? Colors.green : Colors.red,
      ),
    );
    if (res.success) {
      _loadUser();
    }
  }

  Future<void> _showChangePasswordDialog() async {
    final currentPwController = TextEditingController();
    final newPwController = TextEditingController();
    final confirmPwController = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Đổi mật khẩu'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: currentPwController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Mật khẩu hiện tại',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: newPwController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Mật khẩu mới',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: confirmPwController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Xác nhận mật khẩu mới',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Hủy')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Đổi')),
        ],
      ),
    );

    if (confirmed != true) return;

    if (newPwController.text != confirmPwController.text) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Mật khẩu mới không khớp'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final res = await _authService.changePassword(
      currentPassword: currentPwController.text,
      newPassword: newPwController.text,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(res.message),
        backgroundColor: res.success ? Colors.green : Colors.red,
      ),
    );
  }

  Future<void> _showBlockedUsers() async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.6,
          minChildSize: 0.3,
          maxChildSize: 0.9,
          expand: false,
          builder: (_, scrollController) {
            return Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  child: const Text(
                    'Danh sách chặn',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: StreamBuilder<QuerySnapshot>(
                    stream: _friendService.getBlockedUsersStream(),
                    builder: (context, snapshot) {
                      final docs = snapshot.data?.docs ?? [];
                      if (docs.isEmpty) {
                        return Center(
                          child: Text('Không có ai bị chặn',
                              style: TextStyle(color: Colors.grey[500])),
                        );
                      }
                      return ListView.builder(
                        controller: scrollController,
                        itemCount: docs.length,
                        itemBuilder: (context, index) {
                          final data =
                              docs[index].data() as Map<String, dynamic>;
                          final blockedUid =
                              data['blockedUid'] as String;
                          return FutureBuilder<UserModel?>(
                            future:
                                _friendService.getUserById(blockedUid),
                            builder: (context, userSnap) {
                              final user = userSnap.data;
                              return ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: Colors.grey,
                                  child: Text(
                                    user?.displayName.isNotEmpty == true
                                        ? user!.displayName[0]
                                            .toUpperCase()
                                        : '?',
                                    style: const TextStyle(
                                        color: Colors.white),
                                  ),
                                ),
                                title: Text(
                                    user?.displayName ?? 'Đang tải...'),
                                subtitle: user != null
                                    ? Text('@${user.username}')
                                    : null,
                                trailing: TextButton(
                                  onPressed: () async {
                                    await _friendService
                                        .unblockUser(blockedUid);
                                  },
                                  child: const Text('Bỏ chặn',
                                      style: TextStyle(
                                          color: Color(0xFF0088CC))),
                                ),
                              );
                            },
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
