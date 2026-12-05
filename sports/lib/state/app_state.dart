import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/repository.dart';

enum AuthRole { scorer, obsOperator }

class AuthSession {
  const AuthSession({
    required this.name,
    required this.email,
    required this.token,
    required this.role,
  });

  final String name;
  final String email;
  final String token;
  final AuthRole role;
}

/// App-wide state: the local profile, auth session and the Pro flag.
/// Deliberately small — match state lives in its own controller.
class AppState extends ChangeNotifier {
  AppState(this.repository);

  final CricketRepository repository;

  bool _pro = false;
  String _userName = 'You';
  AuthSession? _session;

  bool get isPro => _pro;
  String get userName => _userName;
  AuthSession? get session => _session;
  bool get isLoggedIn => _session != null;
  bool get isObsOperator => _session?.role == AuthRole.obsOperator;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _pro = prefs.getBool('pro') ?? false;

    final role = prefs.getString('auth_role');
    final authName = prefs.getString('auth_name');
    final authEmail = prefs.getString('auth_email');
    final authToken = prefs.getString('auth_token') ?? '';
    if (role == AuthRole.obsOperator.name) {
      _session = AuthSession(
        name: authName ?? 'OBS Operator',
        email: authEmail ?? 'obs_123',
        token: authToken,
        role: AuthRole.obsOperator,
      );
    } else if (role == AuthRole.scorer.name && (authName ?? '').isNotEmpty) {
      _session = AuthSession(
        name: authName!,
        email: authEmail ?? '',
        token: authToken,
        role: AuthRole.scorer,
      );
    }

    _userName =
        prefs.getString('userName') ??
        (_session?.role == AuthRole.scorer ? _session!.name : 'You');
    notifyListeners();
  }

  Future<void> signInScorer({
    required String name,
    required String email,
    required String token,
  }) async {
    _session = AuthSession(
      name: name.trim().isEmpty ? 'Scorer' : name.trim(),
      email: email.trim(),
      token: token,
      role: AuthRole.scorer,
    );
    _userName = _session!.name;
    notifyListeners();

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('auth_role', AuthRole.scorer.name);
    await prefs.setString('auth_name', _session!.name);
    await prefs.setString('auth_email', _session!.email);
    await prefs.setString('auth_token', token);
    await prefs.setString('userName', _userName);
  }

  Future<void> signInObs() async {
    _session = const AuthSession(
      name: 'OBS Operator',
      email: 'obs_123',
      token: 'obs-secret-session',
      role: AuthRole.obsOperator,
    );
    notifyListeners();

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('auth_role', AuthRole.obsOperator.name);
    await prefs.setString('auth_name', _session!.name);
    await prefs.setString('auth_email', _session!.email);
    await prefs.setString('auth_token', _session!.token);
  }

  Future<void> signOut() async {
    _session = null;
    notifyListeners();

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('auth_role');
    await prefs.remove('auth_name');
    await prefs.remove('auth_email');
    await prefs.remove('auth_token');
  }

  int _backendRevision = 0;
  int get backendRevision => _backendRevision;

  /// Fired when the backend URL is saved so live strips re-fetch immediately.
  void bumpBackend() {
    _backendRevision++;
    notifyListeners();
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
  const AppScope({super.key, required AppState state, required super.child})
    : super(notifier: state);

  static AppState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope is missing from the widget tree');
    return scope!.notifier!;
  }
}
