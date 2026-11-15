import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/utils/user_prefs.dart';

/// Quản lý chế độ giao diện (Theo hệ thống / Sáng / Tối), lưu ngay vào [UserPrefs].
class ThemeCubit extends Cubit<ThemeMode> {
  ThemeCubit(this._prefs) : super(_fromString(_prefs.themeMode));

  final UserPrefs _prefs;

  String get modeKey => _prefs.themeMode;

  String get modeLabel => labelForKey(_prefs.themeMode);

  static String labelForKey(String key) {
    switch (key) {
      case 'light':
        return 'Sáng';
      case 'dark':
        return 'Tối';
      default:
        return 'Theo hệ thống';
    }
  }

  static ThemeMode _fromString(String v) {
    switch (v) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  Future<void> setMode(String key) async {
    await _prefs.setThemeMode(key);
    emit(_fromString(key));
  }
}

