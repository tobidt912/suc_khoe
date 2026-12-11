import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:hive/hive.dart';
import 'package:uuid/uuid.dart';

class AuthException implements Exception {
  final String message;
  AuthException(this.message);
  @override
  String toString() => message;
}

class AuthService {
  AuthService({
    required Box<dynamic> metaBox,
    required this.isFirebaseConfigured,
  }) : _meta = metaBox;

  final Box<dynamic> _meta;
  final bool isFirebaseConfigured;

  static const String _deviceIdKey = 'deviceUserId';
  static const String _localNameKey = 'pref_localDisplayName';

  bool get isLocalMode => !isFirebaseConfigured;

  FirebaseAuth? get _auth =>
      isFirebaseConfigured ? FirebaseAuth.instance : null;

  /// Kiểm tra Firebase đã khởi tạo thành công chưa.
  static bool detectFirebaseConfigured() {
    try {
      return Firebase.apps.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Stream<User?> get authStateChanges {
    final auth = _auth;
    if (auth == null) return Stream<User?>.value(null);
    return auth.authStateChanges();
  }

  /// Local: id thiết bị (tạo 1 lần, lưu trong box meta). Firebase: uid đang đăng nhập (null nếu chưa).
  String? get currentUserId {
    final auth = _auth;
    if (auth == null) return _deviceId();
    return auth.currentUser?.uid;
  }

  String? get currentEmail => _auth?.currentUser?.email;

  String? get currentDisplayName {
    final local = (_meta.get(_localNameKey) as String?)?.trim();
    if (local != null && local.isNotEmpty) return local;
    return _auth?.currentUser?.displayName;
  }

  String? get currentPhotoUrl => _auth?.currentUser?.photoURL;

  /// Lấy Firebase ID Token hiện tại để xác thực với proxy AI (null nếu dùng Local/chưa đăng nhập).
  Future<String?> getIdToken({bool forceRefresh = false}) async {
    final user = _auth?.currentUser;
    if (user == null) return null;
    try {
      return await user.getIdToken(forceRefresh);
    } catch (_) {
      return null;
    }
  }

  String _deviceId() {
    var id = _meta.get(_deviceIdKey) as String?;
    if (id == null) {
      id = const Uuid().v4();
      _meta.put(_deviceIdKey, id);
    }
    return id;
  }

  Future<void> signIn(String email, String password) async {
    final auth = _auth;
    if (auth == null) {
      throw AuthException(
        'Firebase chưa được cấu hình, app đang chạy chế độ local.',
      );
    }
    try {
      await auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      await _meta.delete(_localNameKey);
    } on FirebaseAuthException catch (e) {
      throw AuthException(_vietnameseMessage(e.code));
    } catch (_) {
      throw AuthException(
        'Không thể đăng nhập. Vui lòng kiểm tra kết nối mạng.',
      );
    }
  }

  Future<void> register(
    String email,
    String password,
    String displayName,
  ) async {
    final auth = _auth;
    if (auth == null) {
      throw AuthException(
        'Firebase chưa được cấu hình, app đang chạy chế độ local.',
      );
    }
    try {
      final cred = await auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final user = cred.user;
      if (user != null) {
        await user.updateDisplayName(displayName.trim());
        await _meta.put(_localNameKey, displayName.trim());
        try {
          await FirebaseFirestore.instance
              .collection('users')
              .doc(user.uid)
              .set({
                'email': email.trim(),
                'displayName': displayName.trim(),
                'role': 'user',
              });
        } catch (_) {
          // Ghi hồ sơ lên Firestore thất bại (offline) không chặn việc đăng ký.
        }
      }
    } on FirebaseAuthException catch (e) {
      throw AuthException(_vietnameseMessage(e.code));
    } catch (_) {
      throw AuthException('Không thể đăng ký. Vui lòng kiểm tra kết nối mạng.');
    }
  }

  /// Đổi biệt danh / tên hiển thị của người dùng hiện tại, cập nhật cả Firebase Auth và doc `users`.
  Future<void> updateDisplayName(String displayName) async {
    final trimmed = displayName.trim();
    if (trimmed.isEmpty) {
      throw AuthException('Tên hiển thị không được để trống');
    }
    await _meta.put(_localNameKey, trimmed);
    final user = _auth?.currentUser;
    if (user != null) {
      try {
        await user.updateDisplayName(trimmed);
        await user.reload();
      } catch (_) {
        // Offline: đã lưu trong metaBox để hiện ngay trên máy.
      }
      try {
        await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .set({
              'email': user.email ?? '',
              'displayName': trimmed,
              'role': 'user',
            }, SetOptions(merge: true));
      } catch (_) {
        // Offline hoặc lỗi quyền: bỏ qua để không chặn đổi tên trên máy.
      }
    }
  }

  /// Gửi email đặt lại mật khẩu (dùng ở màn đăng nhập khi quên mật khẩu).
  Future<void> sendPasswordReset(String email) async {
    final auth = _auth;
    if (auth == null) {
      throw AuthException(
        'Firebase chưa được cấu hình, app đang chạy chế độ local.',
      );
    }
    try {
      await auth.sendPasswordResetEmail(email: email.trim());
    } on FirebaseAuthException catch (e) {
      throw AuthException(_vietnameseMessage(e.code));
    } catch (_) {
      throw AuthException(
        'Không thể gửi email. Vui lòng kiểm tra kết nối mạng.',
      );
    }
  }

  /// Đổi mật khẩu cho tài khoản đang đăng nhập (xác thực lại bằng mật khẩu hiện tại).
  Future<void> changePassword(
    String currentPassword,
    String newPassword,
  ) async {
    final user = _auth?.currentUser;
    final email = user?.email;
    if (user == null || email == null) {
      throw AuthException('Bạn chưa đăng nhập.');
    }
    try {
      await user.reauthenticateWithCredential(
        EmailAuthProvider.credential(email: email, password: currentPassword),
      );
      await user.updatePassword(newPassword);
    } on FirebaseAuthException catch (e) {
      switch (e.code) {
        case 'wrong-password':
        case 'invalid-credential':
          throw AuthException('Mật khẩu hiện tại không đúng');
        default:
          throw AuthException(_vietnameseMessage(e.code));
      }
    } catch (_) {
      throw AuthException(
        'Không thể đổi mật khẩu. Vui lòng kiểm tra kết nối mạng.',
      );
    }
  }

  Future<void> signOut() async {
    await _meta.delete(_localNameKey);
    await _auth?.signOut();
  }

  String _vietnameseMessage(String code) {
    switch (code) {
      case 'invalid-email':
        return 'Email không hợp lệ';
      case 'user-disabled':
        return 'Tài khoản đã bị vô hiệu hóa';
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return 'Email hoặc mật khẩu không đúng';
      case 'email-already-in-use':
        return 'Email này đã được đăng ký';
      case 'weak-password':
        return 'Mật khẩu quá yếu (tối thiểu 6 ký tự)';
      case 'network-request-failed':
        return 'Không có kết nối mạng';
      case 'too-many-requests':
        return 'Thử quá nhiều lần, vui lòng đợi một lúc';
      default:
        return 'Đã xảy ra lỗi ($code)';
    }
  }
}
