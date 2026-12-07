import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/match_api.dart';
import '../data/repository.dart';

enum AuthRole { scorer, obsOperator }

class AuthSession {
  const AuthSession({
    required this.id,
    required this.name,
    required this.email,
    required this.token,
    required this.role,
  });

  final String id;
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
  String _phone = '';
  int _followers = 0;
  DateTime? _proUntil;
  AuthSession? _session;

  bool get isPro => _pro;
  String get userName => _userName;
  String get userId => _session?.id ?? '';
  String get phone => _phone;
  int get followers => _followers;
  DateTime? get proUntil => _proUntil;
  AuthSession? get session => _session;
  bool get isLoggedIn => _session != null;
  bool get isObsOperator => _session?.role == AuthRole.obsOperator;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _pro = prefs.getBool('pro') ?? false;
    _phone = prefs.getString('phone') ?? '';
    _followers = prefs.getInt('followers') ?? 0;
    final proUntil = prefs.getString('pro_until');
    _proUntil = proUntil == null ? null : DateTime.tryParse(proUntil);
    if (_pro && _proUntil == null) {
      final now = DateTime.now();
      _proUntil = DateTime(now.year + 1, now.month, now.day);
      await prefs.setString('pro_until', _proUntil!.toIso8601String());
    }

    final role = prefs.getString('auth_role');
    final authId = prefs.getString('auth_id') ?? '';
    final authName = prefs.getString('auth_name');
    final authEmail = prefs.getString('auth_email');
    final authToken = prefs.getString('auth_token') ?? '';
    if (role == AuthRole.obsOperator.name) {
      _session = AuthSession(
        id: authId.isEmpty ? 'obs' : authId,
        name: authName ?? 'OBS Operator',
        email: authEmail ?? 'obs_123',
        token: authToken,
        role: AuthRole.obsOperator,
      );
    } else if (role == AuthRole.scorer.name && (authName ?? '').isNotEmpty) {
      _session = AuthSession(
        id: authId,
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
    required String id,
    required String name,
    required String email,
    required String token,
  }) async {
    _session = AuthSession(
      id: id,
      name: name.trim().isEmpty ? 'Scorer' : name.trim(),
      email: email.trim(),
      token: token,
      role: AuthRole.scorer,
    );
    _userName = _session!.name;
    notifyListeners();

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('auth_role', AuthRole.scorer.name);
    await prefs.setString('auth_id', id);
    await prefs.setString('auth_name', _session!.name);
    await prefs.setString('auth_email', _session!.email);
    await prefs.setString('auth_token', token);
    await prefs.setString('userName', _userName);
  }

  Future<void> signInObs() async {
    _session = const AuthSession(
      id: 'obs',
      name: 'OBS Operator',
      email: 'obs_123',
      token: 'obs-secret-session',
      role: AuthRole.obsOperator,
    );
    notifyListeners();

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('auth_role', AuthRole.obsOperator.name);
    await prefs.setString('auth_id', 'obs');
    await prefs.setString('auth_name', _session!.name);
    await prefs.setString('auth_email', _session!.email);
    await prefs.setString('auth_token', _session!.token);
  }

  Future<void> signOut() async {
    _session = null;
    notifyListeners();

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('auth_role');
    await prefs.remove('auth_id');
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
    if (value && _proUntil == null) {
      final now = DateTime.now();
      _proUntil = DateTime(now.year + 1, now.month, now.day);
    }
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('pro', value);
    if (_proUntil == null) {
      await prefs.remove('pro_until');
    } else {
      await prefs.setString('pro_until', _proUntil!.toIso8601String());
    }
  }

  Future<void> setUserName(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    _userName = trimmed;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('userName', trimmed);
  }

  Future<void> setPhone(String phone) async {
    _phone = phone.trim();
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('phone', _phone);
  }

  /// Clears local preferences. With [keepSession], the account stays signed in.
  Future<void> clearLocalData({bool keepSession = false}) async {
    final session = _session;
    final userName = _userName;
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    if (keepSession && session != null) {
      await prefs.setString('auth_role', session.role.name);
      await prefs.setString('auth_name', session.name);
      await prefs.setString('auth_email', session.email);
      await prefs.setString('auth_token', session.token);
      await prefs.setString('userName', userName);
      _userName = userName;
    } else {
      _session = null;
      _userName = 'You';
    }
    _pro = false;
    _proUntil = null;
    _phone = '';
    _followers = 0;
    notifyListeners();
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
