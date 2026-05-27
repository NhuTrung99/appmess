// ============================================================
// chat_detail_screen.dart - Màn hình chat 1-1
// ------------------------------------------------------------
// Hiển thị bóng chat xanh (mình gửi), bóng chat xám (bạn gửi),
// và tự cuộn xuống khi có tin mới.
//
// Stream realtime: Dùng StreamBuilder lắng nghe Firestore.
// Mỗi khi có tin nhắn mới (dù từ thiết bị khác), UI tự cập nhật.
// ============================================================

import 'dart:io';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../services/chat_service.dart';
import '../services/friend_service.dart';
import '../services/crypto_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:url_launcher/url_launcher.dart';

class ChatDetailScreen extends StatefulWidget {
  final String conversationId;
  final String friendName;
  final String friendUid;

  const ChatDetailScreen({
    super.key,
    required this.conversationId,
    required this.friendName,
    required this.friendUid,
  });

  @override
  State<ChatDetailScreen> createState() => _ChatDetailScreenState();
}

class _ChatDetailScreenState extends State<ChatDetailScreen> {
  final _messageController = TextEditingController();
  final _chatService = ChatService();
  final _friendService = FriendService();
  final _cryptoService = CryptoService();
  final _scrollController = ScrollController();
  final _myUid = FirebaseAuth.instance.currentUser!.uid;
  bool _isSendingFile = false;

  void _sendMessage() async {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;

    // Kiểm tra block trước khi gửi
    if (await _friendService.isBlocked(widget.friendUid) ||
        await _friendService.isBlockedByUser(widget.friendUid)) {
      return;
    }

    _chatService.sendMessage(widget.conversationId, text, otherUid: widget.friendUid);
    _messageController.clear();
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final image = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
    );
    if (image == null) return;

    final file = File(image.path);
    final fileSize = await file.length();
    if (fileSize > ChatService.maxFileSizeBytes) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Ảnh quá lớn (tối đa 25MB)'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }

    setState(() => _isSendingFile = true);
    final result = await _chatService.sendFileMessage(
      conversationId: widget.conversationId,
      file: file,
      fileName: image.name,
      type: 'image',
      otherUid: widget.friendUid,
    );
    setState(() => _isSendingFile = false);

    if (!result.success && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.message), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _pickFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.any,
      allowMultiple: false,
    );
    if (result == null || result.files.isEmpty) return;

    final pickedFile = result.files.first;
    if (pickedFile.path == null) return;

    if (pickedFile.size > ChatService.maxFileSizeBytes) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('File quá lớn (tối đa 25MB)'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }

    setState(() => _isSendingFile = true);
    final sendResult = await _chatService.sendFileMessage(
      conversationId: widget.conversationId,
      file: File(pickedFile.path!),
      fileName: pickedFile.name,
      type: 'file',
      otherUid: widget.friendUid,
    );
    setState(() => _isSendingFile = false);

    if (!sendResult.success && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(sendResult.message), backgroundColor: Colors.red),
      );
    }
  }

  void _showAttachmentOptions() {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading:
                  const Icon(Icons.image, color: Color(0xFF0088CC)),
              title: const Text('Gửi ảnh'),
              onTap: () {
                Navigator.pop(ctx);
                _pickImage();
              },
            ),
            ListTile(
              leading: const Icon(Icons.attach_file,
                  color: Color(0xFF0088CC)),
              title: const Text('Gửi tệp'),
              subtitle: const Text('Tối đa 25MB'),
              onTap: () {
                Navigator.pop(ctx);
                _pickFile();
              },
            ),
          ],
        ),
      ),
    );
  }

  String _formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: StreamBuilder<DocumentSnapshot>(
          stream: _friendService.getUserStatusStream(widget.friendUid),
          builder: (context, statusSnap) {
            final statusData =
                statusSnap.data?.data() as Map<String, dynamic>?;
            final isOnline = statusData?['isOnline'] == true;
            String subtitle;
            if (isOnline) {
              subtitle = 'Đang hoạt động';
            } else {
              final lastSeen = statusData?['lastSeen'] as Timestamp?;
              if (lastSeen != null) {
                final diff =
                    DateTime.now().difference(lastSeen.toDate());
                if (diff.inMinutes < 1) {
                  subtitle = 'Vừa mới truy cập';
                } else if (diff.inMinutes < 60) {
                  subtitle = '${diff.inMinutes} phút trước';
                } else if (diff.inHours < 24) {
                  subtitle = '${diff.inHours} giờ trước';
                } else {
                  subtitle = '${diff.inDays} ngày trước';
                }
              } else {
                subtitle = 'Ngoại tuyến';
              }
            }
            return Row(
              children: [
                Stack(
                  children: [
                    CircleAvatar(
                      radius: 18,
                      backgroundColor: Colors.white24,
                      child: Text(
                        widget.friendName.isNotEmpty
                            ? widget.friendName[0].toUpperCase()
                            : '?',
                        style: const TextStyle(
                            color: Colors.white, fontSize: 16),
                      ),
                    ),
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: isOnline ? Colors.green : Colors.grey,
                          shape: BoxShape.circle,
                          border:
                              Border.all(color: Colors.white, width: 1.5),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.friendName,
                        style: const TextStyle(fontSize: 16)),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: isOnline
                            ? Colors.greenAccent
                            : Colors.white70,
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
        backgroundColor: const Color(0xFF0088CC),
        foregroundColor: Colors.white,
        actions: [
          StreamBuilder<DocumentSnapshot>(
            stream: _friendService.getBlockDocStream(
                _myUid, widget.friendUid),
            builder: (context, blockSnap) {
              final iBlocked = blockSnap.data?.exists == true;
              if (iBlocked) {
                // Đã chặn → hiện nút bỏ chặn
                return IconButton(
                  icon: const Icon(Icons.block, color: Colors.redAccent),
                  tooltip: 'Bỏ chặn',
                  onPressed: () async {
                    await _friendService.unblockUser(widget.friendUid);
                  },
                );
              }
              return PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert),
                onSelected: (value) async {
                  if (value == 'block') {
                    final confirm = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Chặn người dùng'),
                        content: Text(
                            'Chặn ${widget.friendName}? Họ sẽ không thể liên lạc với bạn.'),
                        actions: [
                          TextButton(
                              onPressed: () => Navigator.pop(ctx, false),
                              child: const Text('Không')),
                          TextButton(
                              onPressed: () => Navigator.pop(ctx, true),
                              child: const Text('Chặn',
                                  style: TextStyle(color: Colors.red))),
                        ],
                      ),
                    );
                    if (confirm == true) {
                      await _friendService.blockUser(widget.friendUid);
                    }
                  }
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(
                    value: 'block',
                    child: ListTile(
                      leading: Icon(Icons.block, color: Colors.red),
                      title: Text('Chặn'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
      body: Column(
        children: [
          // Danh sách tin nhắn
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: _chatService.getMessages(widget.conversationId),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }

                final messages = snapshot.data?.docs ?? [];

                if (messages.isEmpty) {
                  return Center(
                    child: Text(
                      'Hãy gửi tin nhắn đầu tiên!',
                      style: TextStyle(color: Colors.grey[400]),
                    ),
                  );
                }

                // Auto scroll to bottom khi có tin nhắn mới
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (_scrollController.hasClients) {
                    _scrollController.animateTo(
                      _scrollController.position.maxScrollExtent,
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOut,
                    );
                  }
                });

                return ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.symmetric(
                      horizontal: 12, vertical: 8),
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final data =
                        messages[index].data() as Map<String, dynamic>;
                    final isMe = data['senderId'] == _myUid;
                    final rawContent = data['content'] ?? '';
                    final msgType = data['type'] ?? 'text';
                    final createdAt = data['createdAt'] as Timestamp?;
                    final time = createdAt != null
                        ? '${createdAt.toDate().hour.toString().padLeft(2, '0')}:${createdAt.toDate().minute.toString().padLeft(2, '0')}'
                        : '';

                    // Chỉ giải mã tin nhắn text có prefix "enc:"
                    final needsDecrypt = msgType == 'text' && rawContent.startsWith('enc:');

                    return Align(
                      alignment: isMe
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 3),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 9),
                        constraints: BoxConstraints(
                          maxWidth:
                              MediaQuery.of(context).size.width * 0.72,
                        ),
                        decoration: BoxDecoration(
                          color: isMe
                              ? const Color(0xFF0088CC)
                              : Colors.grey[200],
                          borderRadius: BorderRadius.only(
                            topLeft: const Radius.circular(16),
                            topRight: const Radius.circular(16),
                            bottomLeft: isMe
                                ? const Radius.circular(16)
                                : const Radius.circular(4),
                            bottomRight: isMe
                                ? const Radius.circular(4)
                                : const Radius.circular(16),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: isMe
                              ? CrossAxisAlignment.end
                              : CrossAxisAlignment.start,
                          children: [
                            if (needsDecrypt)
                              FutureBuilder<String>(
                                future: _cryptoService.decryptIfNeeded(
                                    rawContent, widget.friendUid),
                                builder: (context, snap) {
                                  final content = snap.data ??
                                      (snap.connectionState ==
                                              ConnectionState.waiting
                                          ? '🔒...'
                                          : rawContent);
                                  return _buildMessageContent(
                                      data, msgType, content, isMe);
                                },
                              )
                            else
                              _buildMessageContent(
                                  data, msgType, rawContent, isMe),
                            const SizedBox(height: 3),
                            Text(
                              time,
                              style: TextStyle(
                                fontSize: 11,
                                color: isMe
                                    ? Colors.white60
                                    : Colors.grey[500],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          // Ô nhập tin nhắn (ẩn nếu bị chặn)
          _buildMessageInput(),
          // Loading indicator khi đang upload file
          if (_isSendingFile)
            Container(
              color: Colors.black12,
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  SizedBox(width: 8),
                  Text('Đang gửi...', style: TextStyle(fontSize: 13)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // Render nội dung dựa theo loại tin nhắn
  Widget _buildMessageContent(
      Map<String, dynamic> data, String type, String content, bool isMe) {
    if (type == 'image') {
      return GestureDetector(
        onTap: () => _showFullImage(content),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image.network(
            content,
            width: 200,
            fit: BoxFit.cover,
            loadingBuilder: (context, child, loadingProgress) {
              if (loadingProgress == null) return child;
              return SizedBox(
                width: 200,
                height: 150,
                child: Center(
                  child: CircularProgressIndicator(
                    value: loadingProgress.expectedTotalBytes != null
                        ? loadingProgress.cumulativeBytesLoaded /
                            loadingProgress.expectedTotalBytes!
                        : null,
                    strokeWidth: 2,
                  ),
                ),
              );
            },
            errorBuilder: (context, error, stackTrace) => Container(
              width: 200,
              height: 100,
              color: Colors.grey[300],
              child: const Center(
                child: Icon(Icons.broken_image, color: Colors.grey),
              ),
            ),
          ),
        ),
      );
    }

    if (type == 'file') {
      final fileName = data['fileName'] ?? 'Tệp';
      final fileSize = data['fileSize'] as int? ?? 0;
      final fileExt = (data['fileExt'] ?? '').toString().toUpperCase();
      return GestureDetector(
        onTap: () async {
          final url = Uri.parse(content);
          if (await canLaunchUrl(url)) {
            await launchUrl(url, mode: LaunchMode.externalApplication);
          }
        },
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: isMe ? Colors.white24 : Colors.grey[300],
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                Icons.insert_drive_file,
                color: isMe ? Colors.white : const Color(0xFF0088CC),
                size: 28,
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    fileName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isMe ? Colors.white : Colors.black87,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  Text(
                    '${fileExt.isNotEmpty ? "$fileExt · " : ""}${_formatFileSize(fileSize)}',
                    style: TextStyle(
                      color: isMe ? Colors.white70 : Colors.grey[600],
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    // Text message (mặc định)
    return Text(
      content,
      style: TextStyle(
        color: isMe ? Colors.white : Colors.black87,
        fontSize: 15,
      ),
    );
  }

  void _showFullImage(String imageUrl) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            elevation: 0,
          ),
          body: Center(
            child: InteractiveViewer(
              child: Image.network(imageUrl),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMessageInput() {
    // Dùng 2 StreamBuilder lồng để theo dõi trạng thái chặn realtime
    // Stream 1: mình chặn họ
    return StreamBuilder<DocumentSnapshot>(
      stream: _friendService.getBlockDocStream(_myUid, widget.friendUid),
      builder: (context, iBlockedSnap) {
        final iBlocked = iBlockedSnap.data?.exists == true;

        // Stream 2: họ chặn mình
        return StreamBuilder<DocumentSnapshot>(
          stream: _friendService.getBlockDocStream(widget.friendUid, _myUid),
          builder: (context, theyBlockedSnap) {
            final theyBlocked = theyBlockedSnap.data?.exists == true;

            // Trường hợp mình chặn họ
            if (iBlocked) {
              return Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: Colors.grey[100],
                  border: Border(
                    top: BorderSide(color: Colors.grey[300]!),
                  ),
                ),
                child: SafeArea(
                  child: Row(
                    children: [
                      const Icon(Icons.block, color: Colors.red, size: 20),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Bạn đã chặn người dùng này',
                          style: TextStyle(color: Colors.red),
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          await _friendService
                              .unblockUser(widget.friendUid);
                        },
                        child: const Text('Bỏ chặn',
                            style: TextStyle(color: Color(0xFF0088CC))),
                      ),
                    ],
                  ),
                ),
              );
            }

            // Trường hợp họ chặn mình
            if (theyBlocked) {
              return Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 16, vertical: 16),
                decoration: BoxDecoration(
                  color: Colors.grey[100],
                  border: Border(
                    top: BorderSide(color: Colors.grey[300]!),
                  ),
                ),
                child: SafeArea(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.info_outline, color: Colors.grey[500], size: 20),
                      const SizedBox(width: 8),
                      Text(
                        'Người dùng hiện không thể liên lạc',
                        style: TextStyle(color: Colors.grey[600]),
                      ),
                    ],
                  ),
                ),
              );
            }

            // Bình thường — hiện ô nhập tin nhắn
            return Container(
              padding: const EdgeInsets.symmetric(
                  horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Colors.grey.withValues(alpha: 0.2),
                    blurRadius: 4,
                    offset: const Offset(0, -1),
                  ),
                ],
              ),
              child: SafeArea(
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.add_circle_outline,
                          color: Color(0xFF0088CC)),
                      onPressed: _showAttachmentOptions,
                    ),
                    Expanded(
                      child: TextField(
                        controller: _messageController,
                        maxLines: null,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _sendMessage(),
                        decoration: InputDecoration(
                          hintText: 'Nhập tin nhắn...',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: BorderSide.none,
                          ),
                          filled: true,
                          fillColor: Colors.grey[100],
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 10),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    CircleAvatar(
                      backgroundColor: const Color(0xFF0088CC),
                      child: IconButton(
                        icon: const Icon(Icons.send,
                            color: Colors.white, size: 20),
                        onPressed: _sendMessage,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
