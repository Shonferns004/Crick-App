import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/repository.dart';
import '../ui/theme.dart';

/// App-wide state: theme choice, the local profile, and the Pro flag.
/// Deliberately small — match state lives in its own controller.
class AppState extends ChangeNotifier {
  AppState(this.repository);

  final CricketRepository repository;

  ThemeMode _themeMode = ThemeMode.system;
  AppThemeVariant _variant = AppThemeVariant.classic;
  bool _pro = false;
  String _userName = 'You';

  ThemeMode get themeMode => _themeMode;
  AppThemeVariant get themeVariant => _variant;
  bool get isPro => _pro;
  String get userName => _userName;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _themeMode = ThemeMode.values[prefs.getInt('themeMode') ?? ThemeMode.system.index];
    final savedVariant = prefs.getString('themeVariant');
    _variant = AppThemeVariant.values.firstWhere(
      (v) => v.name == savedVariant,
      orElse: () => AppThemeVariant.classic,
    );
    _pro = prefs.getBool('pro') ?? false;
    _userName = prefs.getString('userName') ?? 'You';
    notifyListeners();
  }

  Future<void> setThemeVariant(AppThemeVariant variant) async {
    _variant = variant;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('themeVariant', variant.name);
  }

  int _backendRevision = 0;
  int get backendRevision => _backendRevision;

  /// Fired when the backend URL is saved so live strips re-fetch immediately.
  void bumpBackend() {
    _backendRevision++;
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('themeMode', mode.index);
  }

  Future<void> setPro(bool value) async {
    _pro = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('pro', value);
  }

  Future<void> setUserName(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    _userName = trimmed;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('userName', trimmed);
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);

  static AppState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope is missing from the widget tree');
    return scope!.notifier!;
  }
}
