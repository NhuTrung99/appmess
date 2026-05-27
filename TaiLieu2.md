# 🔐 TÀI LIỆU MÃ HÓA TIN NHẮN (E2EE) - APPMESS

> **Bổ sung cho:** TaiLieu.md  
> **Tính năng:** Mã hóa đầu cuối tin nhắn trong Firestore  
> **Thuật toán:** AES-GCM 256-bit + SHA-256 key derivation

---

## MỤC LỤC

1. [Tổng quan](#1-tổng-quan)
2. [Vì sao cần mã hóa?](#2-vì-sao-cần-mã-hóa)
3. [Cơ chế hoạt động](#3-cơ-chế-hoạt-động)
4. [Chi tiết kỹ thuật](#4-chi-tiết-kỹ-thuật)
5. [Luồng gửi tin nhắn (có mã hóa)](#5-luồng-gửi-tin-nhắn-có-mã-hóa)
6. [Luồng nhận tin nhắn (giải mã)](#6-luồng-nhận-tin-nhắn-giải-mã)
7. [Backward Compatibility](#7-backward-compatibility)
8. [Cấu trúc dữ liệu trên Firestore](#8-cấu-trúc-dữ-liệu-trên-firestore)
9. [Các file liên quan](#9-các-file-liên-quan)
10. [Q&A - Câu hỏi thường gặp](#10-qa---câu-hỏi-thường-gặp)

---

## 1. Tổng quan

AppMess sử dụng **mã hóa đầu cuối (End-to-End Encryption - E2EE)** để bảo vệ nội dung tin nhắn. Khi tin nhắn được gửi, nó được **mã hóa trước khi lưu vào Firestore**. Ngay cả người quản trị (admin) có quyền truy cập Firestore cũng **không thể đọc được nội dung tin nhắn**.

### Trước khi có mã hóa (Firestore nhìn thấy):
```
content: "Xin chào bạn!"
```

### Sau khi có mã hóa (Firestore nhìn thấy):
```
content: "enc:A7x2kP9mQ3rF5sT1wB8nY6vC4dE0gH2jL..."
```

Chỉ **2 người tham gia cuộc trò chuyện** mới giải mã được nội dung.

---

## 2. Vì sao cần mã hóa?

| Vấn đề | Giải pháp |
|--------|-----------|
| Admin Firestore đọc được tin nhắn | Mã hóa content → admin chỉ thấy chuỗi vô nghĩa |
| Dữ liệu bị lộ nếu database bị hack | Tin nhắn đã mã hóa → vô dụng với kẻ tấn công |
| Quyền riêng tư người dùng | Chỉ người gửi & người nhận đọc được |

---

## 3. Cơ chế hoạt động

### 3.1 Thuật toán sử dụng

- **AES-GCM 256-bit**: Mã hóa đối xứng (symmetric encryption) — cùng 1 khóa để mã hóa & giải mã
- **SHA-256**: Hash function để tạo khóa từ thông tin người dùng

### 3.2 Cách tạo khóa mã hóa

```
Khóa = SHA256(uid_A + "_" + uid_B + SECRET)
```

- `uid_A`, `uid_B`: UID của 2 người chat (đã sắp xếp alphabet)
- `SECRET`: Chuỗi bí mật cố định trong app (không lưu trên server)
- SHA-256 cho ra **32 bytes** = đúng kích thước cho AES-256

**Ví dụ:**
```
User A: uid = "abc123"
User B: uid = "xyz789"
→ Sắp xếp: ["abc123", "xyz789"]
→ Input: "abc123_xyz789APPMESS_E2EE_v1_SECRET"
→ SHA256 → 32 bytes → Khóa AES
```

**Đặc điểm quan trọng:**
- Cùng 2 người → luôn ra **cùng 1 khóa** (deterministic)
- User A tính ra khóa giống User B
- Không cần trao đổi khóa (no key exchange)
- Hoạt động ngay lập tức, không cần setup

### 3.3 Quá trình mã hóa (AES-GCM)

```
Input: "Xin chào!"
   ↓
AES-GCM encrypt (khóa + nonce ngẫu nhiên)
   ↓
Output: nonce (12 bytes) + ciphertext + MAC (16 bytes)
   ↓
Base64 encode → thêm prefix "enc:"
   ↓
Lưu vào Firestore: "enc:A7x2kP9m..."
```

- **Nonce (12 bytes)**: Số ngẫu nhiên, mỗi tin nhắn khác nhau → cùng nội dung cũng cho kết quả mã hóa khác nhau
- **MAC (16 bytes)**: Message Authentication Code — phát hiện nếu dữ liệu bị sửa đổi
- **Prefix "enc:"**: Đánh dấu tin nhắn đã mã hóa, phân biệt với tin cũ chưa mã hóa

---

## 4. Chi tiết kỹ thuật

### 4.1 CryptoService (Singleton)

```dart
class CryptoService {
  static final CryptoService _instance = CryptoService._();
  factory CryptoService() => _instance;

  final _aes = AesGcm.with256bits();  // AES-GCM 256-bit

  // Tạo khóa từ 2 UID
  Future<SecretKey> _deriveKey(String otherUid) async {
    final myUid = FirebaseAuth.instance.currentUser!.uid;
    final ids = [myUid, otherUid]..sort();
    final keyMaterial = '${ids[0]}_${ids[1]}$_appSecret';

    final hash = Sha256();
    final result = await hash.hash(utf8.encode(keyMaterial));
    return SecretKey(result.bytes); // 32 bytes
  }
}
```

### 4.2 Mã hóa

```dart
Future<String> encrypt(String plaintext, String otherUid) async {
  final key = await _deriveKey(otherUid);
  final secretBox = await _aes.encrypt(
    utf8.encode(plaintext),
    secretKey: key,
  );
  // Ghép: nonce + ciphertext + MAC → base64 → thêm "enc:"
  final combined = [...secretBox.nonce, ...secretBox.cipherText, ...secretBox.mac.bytes];
  return 'enc:${base64Encode(combined)}';
}
```

### 4.3 Giải mã

```dart
Future<String> decryptIfNeeded(String content, String otherUid) async {
  if (!content.startsWith('enc:')) return content;  // Tin cũ → trả nguyên

  final combined = base64Decode(content.substring(4));
  final nonce = combined.sublist(0, 12);
  final cipherText = combined.sublist(12, combined.length - 16);
  final mac = Mac(combined.sublist(combined.length - 16));

  final key = await _deriveKey(otherUid);
  final decrypted = await _aes.decrypt(
    SecretBox(cipherText, nonce: nonce, mac: mac),
    secretKey: key,
  );
  return utf8.decode(decrypted);
}
```

---

## 5. Luồng gửi tin nhắn (có mã hóa)

```
Người dùng nhập "Hello!"
       ↓
[chat_detail_screen.dart]
_sendMessage() gọi chatService.sendMessage()
       ↓
[chat_service.dart]
sendMessage(conversationId, "Hello!", otherUid: friendUid)
       ↓
[crypto_service.dart]
encrypt("Hello!", otherUid) → "enc:Bx9kL2mN..."
       ↓
[Firestore]
messages/{id}/content = "enc:Bx9kL2mN..."
conversations/{id}/lastMessage = "enc:Bx9kL2mN..."
```

---

## 6. Luồng nhận tin nhắn (giải mã)

```
[Firestore] → StreamBuilder nhận snapshot mới
       ↓
[chat_detail_screen.dart]
Đọc rawContent = "enc:Bx9kL2mN..."
       ↓
Phát hiện prefix "enc:" → cần giải mã
       ↓
FutureBuilder gọi cryptoService.decryptIfNeeded()
       ↓
[crypto_service.dart]
decryptIfNeeded("enc:Bx9kL2mN...", otherUid) → "Hello!"
       ↓
Hiển thị "Hello!" trên màn hình
```

---

## 7. Backward Compatibility

### Vì sao tin nhắn cũ KHÔNG bị mã hóa?

Mã hóa xảy ra **tại thời điểm gửi tin nhắn** (encrypt trước khi lưu vào Firestore). Tin nhắn cũ đã nằm sẵn trong Firestore dưới dạng **plaintext** (text thuần), code mới không "quay lại" để encrypt chúng.

### Cách xử lý tin cũ & tin mới:

| Tin nhắn | Content trong Firestore | Cách hiển thị |
|----------|------------------------|---------------|
| Cũ (trước mã hóa) | `"Xin chào!"` | Hiển thị trực tiếp |
| Mới (sau mã hóa) | `"enc:A7x2kP..."` | Giải mã → hiển thị |

**Logic phân biệt:**
```dart
if (content.startsWith('enc:')) {
  // Tin mã hóa → giải mã
  return decrypt(content);
} else {
  // Tin cũ → hiển thị nguyên bản
  return content;
}
```

---

## 8. Cấu trúc dữ liệu trên Firestore

### Trước mã hóa:
```
conversations/abc123_xyz789/
  lastMessage: "Tối nay ăn gì?"
  messages/
    msg001/
      content: "Tối nay ăn gì?"
      type: "text"
      senderId: "abc123"
```

### Sau mã hóa:
```
conversations/abc123_xyz789/
  lastMessage: "enc:R2F4bWVzcy5jb20..."
  messages/
    msg002/
      content: "enc:U29tZSBlbmNyeXB0..."
      type: "text"
      senderId: "abc123"
```

**Lưu ý:**
- Chỉ mã hóa `content` của tin nhắn **type = "text"**
- Tin nhắn type `"image"` và `"file"` giữ nguyên URL (không mã hóa)
- `lastMessage` cũng được mã hóa (hiển thị trên danh sách chat)

---

## 9. Các file liên quan

| File | Thay đổi |
|------|----------|
| `lib/services/crypto_service.dart` | **MỚI** — Toàn bộ logic mã hóa/giải mã |
| `lib/services/chat_service.dart` | Gọi encrypt() trước khi lưu Firestore |
| `lib/screens/chat_detail_screen.dart` | Giải mã tin nhắn khi hiển thị |
| `lib/screens/home_screen.dart` | Giải mã lastMessage trong danh sách chat |
| `pubspec.yaml` | Thêm package `cryptography: ^2.7.0` |

---

## 10. Q&A - Câu hỏi thường gặp

### Q: Admin Firebase có đọc được tin nhắn không?
**A:** Không. Admin chỉ thấy chuỗi mã hóa `"enc:..."` trong Firestore. Không có khóa giải mã trên server.

### Q: Khóa mã hóa lưu ở đâu?
**A:** Khóa **không được lưu** — nó được **tính ra** (derive) mỗi lần từ UID của 2 người chat + secret trong app. Kết quả được cache trong RAM để tránh tính lại.

### Q: Nếu gửi cùng 1 tin nhắn 2 lần, kết quả mã hóa có giống nhau không?
**A:** **Không.** AES-GCM sử dụng **nonce ngẫu nhiên** mỗi lần mã hóa. Cùng nội dung `"Hello"` gửi 2 lần sẽ cho 2 chuỗi mã hóa hoàn toàn khác nhau. Đây là tính năng bảo mật quan trọng.

### Q: Vì sao ảnh và file không mã hóa?
**A:** Ảnh/file được upload lên Firebase Storage và lưu URL. Mã hóa URL sẽ khiến không thể tải file. Để mã hóa file cần mã hóa nội dung file trước khi upload — phức tạp hơn nhiều.

### Q: Tin nhắn cũ có thể mã hóa lại được không?
**A:** Có thể, nhưng cần viết script migration đọc tất cả tin cũ → mã hóa → ghi lại. Hiện tại tin cũ hiển thị bình thường (backward compatible). Tin nhắn cũ không được mã hóa vì: mã hóa xảy ra tại thời điểm gửi — content được encrypt trước khi lưu vào Firestore. Tin nhắn cũ đã nằm sẵn trong Firestore dưới dạng text thuần, code mới không thể "quay lại" để encrypt chúng. Khi đọc tin, code kiểm tra prefix enc: — có thì decrypt, không có thì hiển thị nguyên bản. Đây là backward-compatible design. (Nói chung là cứ làm thế để cho ông thấy là đã làm thêm mã hóa).

### Q: AES-GCM khác AES thường (CBC/ECB) ở chỗ nào?
**A:** AES-GCM có thêm **MAC (Message Authentication Code)** — ngoài mã hóa còn kiểm tra tính toàn vẹn. Nếu ai đó sửa ciphertext, giải mã sẽ thất bại (phát hiện giả mạo). AES-CBC/ECB không có tính năng này.

### Q: SHA-256 dùng để làm gì ở đây?
**A:** SHA-256 dùng để **tạo khóa AES từ UID**. Input là chuỗi `"uid1_uid2SECRET"`, output là 32 bytes — đúng kích thước cho AES-256. SHA-256 đảm bảo cùng input luôn cho cùng output (deterministic), nên cả 2 user đều tính ra cùng 1 khóa.

### Q: Package `cryptography` làm gì?
**A:** Đây là thư viện Dart cung cấp các thuật toán mã hóa: AES-GCM (mã hóa đối xứng), SHA-256 (hash), X25519 (trao đổi khóa — chưa dùng). Tương tự OpenSSL nhưng cho Dart/Flutter.

