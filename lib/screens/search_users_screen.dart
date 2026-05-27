// ============================================================
// search_users_screen.dart - Tìm kiếm người dùng
// ------------------------------------------------------------
// Cho phép tìm bạn bằng tên hoặc username (tìm "chứa",
// không chỉ tìm đầu chuỗi). Hiển đúng trạng thái:
// - "Bạn bè" (chip xanh)  → đã là bạn
// - "Đã gửi" (chip xám) → đang chờ chấp nhận
// - "Kết bạn" (nút xanh) → chưa có quan hệ
//
// Dùng Future.wait song song để tải kết quả tìm kiếm,
// danh sách bạn, và danh sách pending cùng lúc (nhanh hơn).
// ============================================================

import 'package:flutter/material.dart';
import '../models/user_model.dart';
import '../services/friend_service.dart';

class SearchUsersScreen extends StatefulWidget {
  const SearchUsersScreen({super.key});

  @override
  State<SearchUsersScreen> createState() => _SearchUsersScreenState();
}

class _SearchUsersScreenState extends State<SearchUsersScreen> {
  final _searchController = TextEditingController();
  final _friendService = FriendService();
  List<UserModel> _results = [];
  bool _isLoading = false;
  final Set<String> _sentRequests = {};
  Set<String> _friendIds = {};
  Set<String> _pendingIds = {};

  Future<void> _search() async {
    final query = _searchController.text.trim();
    if (query.isEmpty) return;

    setState(() => _isLoading = true);

    // Tải trạng thái quan hệ song song với kết quả tìm kiếm
    final resultsFuture = _friendService.searchUsers(query);
    final friendIdsFuture = _friendService.getMyFriendIds();
    final pendingIdsFuture = _friendService.getMySentPendingRequestIds();

    final results = await resultsFuture;
    _friendIds = await friendIdsFuture;
    _pendingIds = await pendingIdsFuture;

    setState(() {
      _results = results;
      _isLoading = false;
    });
  }

  Future<void> _sendRequest(UserModel user) async {
    final result = await _friendService.sendFriendRequest(user.id);
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result.message),
        backgroundColor: result.success ? Colors.green : Colors.orange,
      ),
    );

    if (result.success) {
      setState(() => _sentRequests.add(user.id));
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tìm bạn bè'),
        backgroundColor: const Color(0xFF0088CC),
        foregroundColor: Colors.white,
      ),
      body: Column(
        children: [
          // Ô tìm kiếm
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Nhập tên người dùng hoặc tên hiển thị...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.send),
                  onPressed: _search,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(
                    color: Color(0xFF0088CC),
                    width: 2,
                  ),
                ),
              ),
              onSubmitted: (_) => _search(),
            ),
          ),
          // Kết quả
          if (_isLoading)
            const Padding(
              padding: EdgeInsets.all(32),
              child: CircularProgressIndicator(),
            )
          else if (_results.isEmpty && _searchController.text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                'Không tìm thấy người dùng',
                style: TextStyle(color: Colors.grey[500]),
              ),
            )
          else
            Expanded(
              child: ListView.builder(
                itemCount: _results.length,
                itemBuilder: (context, index) {
                  final user = _results[index];
                  final isFriend = _friendIds.contains(user.id);
                  final isPending = _pendingIds.contains(user.id) ||
                      _sentRequests.contains(user.id);

                  Widget trailingWidget;
                  if (isFriend) {
                    trailingWidget = const Chip(
                      label: Text('Bạn bè'),
                      backgroundColor: Color(0xFF0088CC),
                      labelStyle: TextStyle(color: Colors.white),
                    );
                  } else if (isPending) {
                    trailingWidget = const Chip(
                      label: Text('Đã gửi'),
                      backgroundColor: Colors.grey,
                      labelStyle: TextStyle(color: Colors.white),
                    );
                  } else {
                    trailingWidget = ElevatedButton(
                      onPressed: () => _sendRequest(user),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0088CC),
                        foregroundColor: Colors.white,
                      ),
                      child: const Text('Kết bạn'),
                    );
                  }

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
                    trailing: trailingWidget,
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
