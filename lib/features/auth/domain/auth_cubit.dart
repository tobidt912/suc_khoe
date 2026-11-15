import 'package:flutter_bloc/flutter_bloc.dart';

import '../data/auth_service.dart';

abstract class AuthState {
  const AuthState();
}

class AuthInitial extends AuthState {
  const AuthInitial();
}

class AuthLoading extends AuthState {
  const AuthLoading();
}

class Authenticated extends AuthState {
  final String userId;
  final String? email;
  const Authenticated(this.userId, this.email);
}

class Unauthenticated extends AuthState {
  final bool localMode;
  const Unauthenticated({required this.localMode});
}

class AuthError extends AuthState {
  final String message;
  const AuthError(this.message);
}

class AuthCubit extends Cubit<AuthState> {
  AuthCubit(this._service) : super(const AuthInitial());

  final AuthService _service;

  AuthService get service => _service;

  Future<void> checkAuth() async {
    final uid = _service.currentUserId;
    if (uid != null) {
      emit(Authenticated(uid, _service.currentEmail));
    } else {
      emit(Unauthenticated(localMode: _service.isLocalMode));
    }
  }

  Future<void> signIn(String email, String pw) async {
    emit(const AuthLoading());
    try {
      await _service.signIn(email, pw);
      await checkAuth();
    } on AuthException catch (e) {
      emit(AuthError(e.message));
      emit(Unauthenticated(localMode: _service.isLocalMode));
    }
  }

  Future<void> register(String email, String pw, String name) async {
    emit(const AuthLoading());
    try {
      await _service.register(email, pw, name);
      await checkAuth();
    } on AuthException catch (e) {
      emit(AuthError(e.message));
      emit(Unauthenticated(localMode: _service.isLocalMode));
    }
  }

  Future<void> signOut() async {
    await _service.signOut();
    emit(Unauthenticated(localMode: _service.isLocalMode));
  }
}
