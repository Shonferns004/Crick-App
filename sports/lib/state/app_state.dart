import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/api_client.dart';
import '../data/contact_player.dart';
import '../data/match_api.dart';
import '../data/repository.dart';
import '../data/saved_highlights.dart';
import '../data/scoring_lock.dart';
import '../data/session_store.dart';
import '../data/team_access.dart';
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
  return RegExp(
    r'^/(t/[A-Za-z0-9_-]{1,64}|p/[A-Za-z0-9_.-]{1,40}|invite/(?:(?:team|tournament)/)?[A-Za-z0-9_-]{1,128}|m/[A-Za-z0-9_-]{1,64})$',
  ).hasMatch(route);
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
  String _avatarUrl = '';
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

  /// The number verified by WhatsApp, or the one typed in on older accounts.
  String get phone {
    final verified = _v1User?.phoneE164.trim() ?? '';
    return verified.isNotEmpty ? verified : _phone;
  }

  /// The player's real email; empty until they add one.
  String get email {
    final user = _v1User;
    final value = (user != null ? user.email : (_session?.email ?? '')).trim();
    return isPlaceholderEmail(value) || !value.contains('@') ? '' : value;
  }

  /// The profile picture; empty without one.
  String get avatarUrl => _v1User?.avatarUrl ?? _avatarUrl;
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
    _avatarUrl = prefs.getString('avatar_url') ?? '';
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
    // An earlier version could lose the account while renewing the session,
    // leaving a nameless "Player". The tokens still work, so ask the server.
    final lostAccount =
        (refresh ?? '').isNotEmpty &&
        (access ?? '').isNotEmpty &&
        (prefs.getString('auth_id') ?? '').isEmpty &&
        prefs.getString('auth_role') == AuthRole.scorer.name;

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
    if (lostAccount) {
      _v1AccessToken = access!;
      _v1RefreshToken = refresh!;
    }
    notifyListeners();
    if (lostAccount) unawaited(refreshV1Session());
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
    MatchApi(repository).pushWaiting();
  }

  /// Update the cached account after onboarding completes.
  Future<void> completeV1Onboarding(V1User user) async {
    if (_v1User == null) return;
    _applyV1User(user, _v1AccessToken, _v1RefreshToken);
    await _persistV1Session();
    notifyListeners();
  }

  Future<bool>? _refreshing;

  /// Rotate the refresh token. Returns false when the session is no longer valid.
  /// Callers share one request: the server signs the user out if the same
  /// refresh token is used twice.
  Future<bool> refreshV1Session() =>
      _refreshing ??= _refreshV1Session().whenComplete(
        () => _refreshing = null,
      );

  /// The server said that this session is over; anything else is a passing
  /// problem and no reason to sign in again.
  bool _sessionOver = false;

  /// A working access token to replace [stale], or null when the person has to
  /// sign in again. Throws when the server could not answer right now.
  Future<String?> renewAccessToken(String stale) async {
    if (_v1AccessToken.isNotEmpty && _v1AccessToken != stale) {
      return _v1AccessToken;
    }
    if (await refreshV1Session()) return _v1AccessToken;
    if (_sessionOver || _v1RefreshToken.isEmpty) return null;
    throw const ApiException(
      'No connection. Please check your internet and try again.',
    );
  }

  Future<bool> _refreshV1Session() async {
    if (_v1RefreshToken.isEmpty) return false;
    _sessionOver = false;
    try {
      final api = _v1Api ?? V1Api();
      final next = await api.refresh(refreshToken: _v1RefreshToken);
      // The old token is spent now, so keep the new pair whatever happens next.
      _v1AccessToken = next.accessToken;
      _v1RefreshToken = next.refreshToken;
      await _sessionStore.write('access_token', _v1AccessToken);
      await _sessionStore.write('refresh_token', _v1RefreshToken);
      // A server without the account in its reply must not blank it here.
      final user = next.user.id.isNotEmpty
          ? next.user
          : (_v1User ?? await api.fetchMe(next.accessToken));
      if (user.id.isEmpty) return false;
      _applyV1User(user, next.accessToken, next.refreshToken);
      await _persistV1Session();
      notifyListeners();
      return true;
    } catch (error) {
      _sessionOver = error is V1ApiException && error.status == 401;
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
    ScoringLock.clear();
    TeamAccess.clear();
    notifyListeners();

    await _sessionStore.delete('access_token');
    await _sessionStore.delete('refresh_token');
    await _sessionStore.delete('session_user');
    await PlayerPhones.clear();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('auth_role');
    await prefs.remove('auth_id');
    await prefs.remove('auth_name');
    await prefs.remove('auth_email');
    await prefs.remove('auth_token');
    _avatarUrl = '';
    await prefs.remove('avatar_url');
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
    // A listener may already have opened and consumed the route. Saving it
    // again here would reopen the same link on the next launch.
    final current = _pendingRoute;
    if (current == null) {
      await prefs.remove('pending_route');
    } else {
      await prefs.setString('pending_route', current);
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

  /// Shows [url] as the profile picture. Saving it on the server is done by
  /// the caller.
  Future<void> setAvatarUrl(String url) async {
    final user = _v1User;
    if (user != null) return completeV1Onboarding(user.copyWith(avatarUrl: url));
    _avatarUrl = url;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('avatar_url', url);
  }

  Future<void> setPhone(String phone) async {
    _phone = phone.trim();
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('phone', _phone);
  }

  /// What clearing the settings must not touch: balls and players that have not
  /// reached the server yet, the phone's own name as a scoring device, saved
  /// highlights, and how the app looks.
  static const _kept = {
    'unsaved_matches',
    'saved_highlights',
    'scoring_device',
    'appearance_mode',
    'appearance_accent',
  };

  /// Clears local preferences. With [keepSession], the account stays signed in.
  Future<void> clearLocalData({bool keepSession = false}) async {
    final session = _session;
    final userName = _userName;
    final access = _v1AccessToken;
    final refresh = _v1RefreshToken;
    final v1User = _v1User;
    final prefs = await SharedPreferences.getInstance();
    for (final key in prefs.getKeys()) {
      final keep =
          _kept.contains(key) && (keepSession || key.startsWith('appearance_'));
      if (!keep) await prefs.remove(key);
    }
    if (!keepSession) SavedHighlights.ids.value = const [];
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
