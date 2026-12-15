import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/repository.dart';
import '../data/session_store.dart';
import '../data/v1_api.dart';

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

/// True when [route] is an allowlisted internal deep-link target.
/// Prevents open redirects from external links (see ONBOARDING.md).
bool isAllowedPendingRoute(String? route) {
  if (route == null) return false;
  return RegExp(r'^/(t/[A-Za-z0-9_-]{1,64}|p/[A-Za-z0-9_.-]{1,40}|invite/[A-Za-z0-9_-]{1,64}|m/[A-Za-z0-9_-]{1,64})$')
      .hasMatch(route);
}

/// App-wide state: session (v1 OTP or legacy scorer/OBS), guest mode,
/// pending deep-link route, profile preferences and the Pro flag.
class AppState extends ChangeNotifier {
  AppState(this.repository, {V1Api? api, SessionStore? sessionStore})
    : _v1Api = api,
      _sessionStore = sessionStore ?? SessionStore();

  final CricketRepository repository;
  final V1Api? _v1Api;
  final SessionStore _sessionStore;

  bool _pro = false;
  String _userName = 'You';
  String _phone = '';
  int _followers = 0;
  DateTime? _proUntil;
  AuthSession? _session;
  String _v1AccessToken = '';
  String _v1RefreshToken = '';
  V1User? _v1User;
  bool _guest = false;
  String? _pendingRoute;

  bool get isPro => _pro;
  String get userName => _userName;
  String get userId => _session?.id ?? '';
  String get phone => _phone;
  int get followers => _followers;
  DateTime? get proUntil => _proUntil;
  AuthSession? get session => _session;
  bool get isLoggedIn => _session != null;
  bool get isObsOperator => _session?.role == AuthRole.obsOperator;
  bool get isGuest => _guest;
  String get accessToken => _v1AccessToken;
  String get refreshToken => _v1RefreshToken;
  V1User? get v1User => _v1User;
  String? get pendingRoute => _pendingRoute;

  /// True only for v1 accounts that have not finished required onboarding.
  bool get needsOnboarding =>
      _session != null && (_v1User != null) && !_v1User!.onboardingCompleted;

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

    final pending = prefs.getString('pending_route');
    _pendingRoute = isAllowedPendingRoute(pending) ? pending : null;
    _guest = prefs.getBool('guest_mode') ?? false;

    // V2 OTP session (secure storage) takes precedence over legacy prefs.
    final access = await _sessionStore.read('access_token');
    final refresh = await _sessionStore.read('refresh_token');
    final userJson = await _sessionStore.read('session_user');
    if (access != null &&
        access.isNotEmpty &&
        refresh != null &&
        refresh.isNotEmpty &&
        userJson != null &&
        userJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(userJson);
        if (decoded is Map) {
          final user = V1User.fromJson(Map<String, dynamic>.from(decoded));
          if (user.id.isNotEmpty) {
            _applyV1User(user, access, refresh);
            notifyListeners();
            return;
          }
        }
      } catch (_) {
        // Corrupt stored session: fall back to legacy prefs below.
      }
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

  void _applyV1User(V1User user, String access, String refresh) {
    _v1AccessToken = access;
    _v1RefreshToken = refresh;
    _v1User = user;
    _guest = false;
    _session = AuthSession(
      id: user.id,
      name: user.name.trim().isEmpty ? 'Player' : user.name.trim(),
      email: user.email.trim().isNotEmpty ? user.email.trim() : user.phoneE164,
      token: access,
      role: AuthRole.scorer,
    );
    _userName = _session!.name;
  }

  Future<void> _persistV1Session() async {
    await _sessionStore.write('access_token', _v1AccessToken);
    await _sessionStore.write('refresh_token', _v1RefreshToken);
    await _sessionStore.write(
      'session_user',
      jsonEncode(_v1User?.toJson() ?? const <String, dynamic>{}),
    );
    final prefs = await SharedPreferences.getInstance();
    final session = _session;
    if (session != null) {
      await prefs.setString('auth_role', session.role.name);
      await prefs.setString('auth_id', session.id);
      await prefs.setString('auth_name', session.name);
      await prefs.setString('auth_email', session.email);
      await prefs.setString('auth_token', session.token);
      await prefs.setString('userName', _userName);
    }
    await prefs.remove('guest_mode');
  }

  /// Sign in with a verified WhatsApp OTP session (`/api/v1/auth/otp/verify`).
  Future<void> signInWithV1(V1Session session) async {
    _applyV1User(session.user, session.accessToken, session.refreshToken);
    await _persistV1Session();
    notifyListeners();
  }

  /// Update the cached account after onboarding completes.
  Future<void> completeV1Onboarding(V1User user) async {
    if (_v1User == null) return;
    _applyV1User(user, _v1AccessToken, _v1RefreshToken);
    await _persistV1Session();
    notifyListeners();
  }

  /// Rotate the refresh token. Returns false when the session is no longer valid.
  Future<bool> refreshV1Session() async {
    if (_v1RefreshToken.isEmpty) return false;
    try {
      final api = _v1Api ?? V1Api();
      final next = await api.refresh(refreshToken: _v1RefreshToken);
      _applyV1User(next.user, next.accessToken, next.refreshToken);
      await _persistV1Session();
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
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
    _guest = false;
    notifyListeners();

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('auth_role', AuthRole.scorer.name);
    await prefs.setString('auth_id', id);
    await prefs.setString('auth_name', _session!.name);
    await prefs.setString('auth_email', _session!.email);
    await prefs.setString('auth_token', token);
    await prefs.setString('userName', _userName);
    await prefs.remove('guest_mode');
  }

  Future<void> signInObs() async {
    _session = const AuthSession(
      id: 'obs',
      name: 'OBS Operator',
      email: 'obs_123',
      token: 'obs-secret-session',
      role: AuthRole.obsOperator,
    );
    _guest = false;
    notifyListeners();

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('auth_role', AuthRole.obsOperator.name);
    await prefs.setString('auth_id', 'obs');
    await prefs.setString('auth_name', _session!.name);
    await prefs.setString('auth_email', _session!.email);
    await prefs.setString('auth_token', _session!.token);
    await prefs.remove('guest_mode');
  }

  Future<void> signOut({V1Api? api}) async {
    if (_v1RefreshToken.isNotEmpty) {
      try {
        await (api ?? _v1Api ?? V1Api()).logout(refreshToken: _v1RefreshToken);
      } catch (_) {
        // Local sign-out still proceeds if the server is unreachable.
      }
    }
    _session = null;
    _v1AccessToken = '';
    _v1RefreshToken = '';
    _v1User = null;
    notifyListeners();

    await _sessionStore.delete('access_token');
    await _sessionStore.delete('refresh_token');
    await _sessionStore.delete('session_user');
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('auth_role');
    await prefs.remove('auth_id');
    await prefs.remove('auth_name');
    await prefs.remove('auth_email');
    await prefs.remove('auth_token');
  }

  /// Browse public content without an account (no protected operations).
  Future<void> continueAsGuest() async {
    _guest = true;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('guest_mode', true);
  }

  Future<void> leaveGuest() async {
    _guest = false;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('guest_mode');
  }

  /// Remember a deep-link destination across login/onboarding. Unsafe routes
  /// are ignored (no open redirects).
  Future<void> setPendingRoute(String? route) async {
    final clean = isAllowedPendingRoute(route) ? route : null;
    _pendingRoute = clean;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    if (clean == null) {
      await prefs.remove('pending_route');
    } else {
      await prefs.setString('pending_route', clean);
    }
  }

  /// Returns and clears the pending route (called after onboarding completes).
  String? consumePendingRoute() {
    final route = isAllowedPendingRoute(_pendingRoute) ? _pendingRoute : null;
    if (route != null) {
      _pendingRoute = null;
      SharedPreferences.getInstance().then((prefs) => prefs.remove('pending_route'));
    }
    return route;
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
    final access = _v1AccessToken;
    final refresh = _v1RefreshToken;
    final v1User = _v1User;
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    if (keepSession && session != null) {
      await prefs.setString('auth_role', session.role.name);
      await prefs.setString('auth_id', session.id);
      await prefs.setString('auth_name', session.name);
      await prefs.setString('auth_email', session.email);
      await prefs.setString('auth_token', session.token);
      await prefs.setString('userName', userName);
      _userName = userName;
      if (v1User != null && access.isNotEmpty) {
        _v1AccessToken = access;
        _v1RefreshToken = refresh;
        _v1User = v1User;
        await _persistV1Session();
      }
    } else {
      _session = null;
      _v1AccessToken = '';
      _v1RefreshToken = '';
      _v1User = null;
      _userName = 'You';
      await _sessionStore.delete('access_token');
      await _sessionStore.delete('refresh_token');
      await _sessionStore.delete('session_user');
    }
    _guest = false;
    _pendingRoute = null;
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
