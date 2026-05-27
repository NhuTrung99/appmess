// ============================================================
// user_model.dart - Mô hình dữ liệu người dùng (Data Model)
// ------------------------------------------------------------
// Mỗi user có: id (mã duy nhất), displayName (tên hiển thị),
// username (tên đăng nhập), createdAt (ngày tạo).
//
// Có 2 nhiệm vụ chính:
// 1. toJson() / fromJson() — chuyển đổi qua lại giữa Object
//    Dart và Map (để lưu/đọc Firestore)
// 2. encode() / decode() — chuyển thành chuỗi JSON (ít dùng)
// ============================================================

import 'dart:convert';

class UserModel {
  final String id;          // UID từ Firebase Auth (mã định danh duy nhất)
  final String displayName; // Tên hiển thị (ví dụ: "Nguyễn Văn A")
  final String username;    // Tên đăng nhập (ví dụ: "nguyenvana")
  final String password;    // Không lưu mật khẩu thật (luôn rỗng)
  final String email;       // Email thật (rỗng nếu đăng ký bằng username)
  final String? avatarUrl;  // URL ảnh đại diện (chưa dùng)
  final DateTime createdAt; // Thời điểm tạo tài khoản

  UserModel({
    required this.id,
    required this.displayName,
    required this.username,
    required this.password,
    this.email = '',
    this.avatarUrl,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'id': id,
        'displayName': displayName,
        'username': username,
        'password': password,
        'email': email,
        'avatarUrl': avatarUrl,
        'createdAt': createdAt.toIso8601String(),
      };

  factory UserModel.fromJson(Map<String, dynamic> json) => UserModel(
        id: json['id'],
        displayName: json['displayName'],
        username: json['username'],
        password: json['password'],
        email: json['email'] ?? '',
        avatarUrl: json['avatarUrl'],
        createdAt: DateTime.parse(json['createdAt']),
      );

  String encode() => jsonEncode(toJson());

  static UserModel decode(String source) =>
      UserModel.fromJson(jsonDecode(source));
}
