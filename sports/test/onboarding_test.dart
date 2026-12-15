import 'dart:convert';

import 'package:actiscore/data/repository.dart';
import 'package:actiscore/data/v1_api.dart';
import 'package:actiscore/state/app_state.dart';
import 'package:actiscore/ui/auth_gate.dart';
import 'package:actiscore/ui/onboarding_screens.dart';
import 'package:actiscore/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeV1Api extends V1Api {
  FakeV1Api({this.onboardingRequired = true});

  final bool onboardingRequired;
  final List<String> sentPhones = [];
  final List<String> completedNames = [];
  V1ApiException? sendError;
  V1ApiException? verifyError;
  V1ApiException? onboardError;

  @override
  Future<OtpChallenge> sendOtp({required String phone}) async {
    sentPhones.add(phone);
    if (sendError != null) throw sendError!;
    final now = DateTime.now().millisecondsSinceEpoch;
    return OtpChallenge(
      challengeId: 'otp_fake_1',
      phoneMasked: '********10',
      expiresAt: now + 300000,
      resendAt: now - 1000,
    );
  }

  @override
  Future<OtpChallenge> resendOtp({required String challengeId}) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    return OtpChallenge(
      challengeId: 'otp_fake_2',
      phoneMasked: '********10',
      expiresAt: now + 300000,
      resendAt: now - 1000,
    );
  }

  @override
  Future<V1Session> verifyOtp({
    required String challengeId,
    required String code,
  }) async {
    if (verifyError != null) throw verifyError!;
    final user = V1User(
      id: 'u_fake',
      name: 'Player',
      phoneE164: '+919876543210',
      onboardingCompleted: !onboardingRequired,
    );
    return V1Session(
      accessToken: 'access_fake',
      refreshToken: 'refresh_fake',
      expiresIn: 900,
      user: user,
      newUser: true,
      onboardingRequired: onboardingRequired,
    );
  }

  @override
  Future<V1User> completeOnboarding({
    required String accessToken,
    required String name,
    String? username,
    String termsVersion = 'v1',
  }) async {
    if (onboardError != null) throw onboardError!;
    completedNames.add(name);
    return V1User(
      id: 'u_fake',
      name: name,
      username: username ?? '',
      phoneE164: '+919876543210',
      onboardingCompleted: true,
      termsVersion: termsVersion,
    );
  }
}

Widget wrap(AppState state, Widget child) => AppScope(
  state: state,
  child: MaterialApp(theme: AppTheme.build(), home: child),
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('pending route allowlist blocks open redirects and clears on consume', () async {
    final state = AppState(CricketRepository());
    await state.load();
    await state.setPendingRoute('/t/abc123');
    expect(state.pendingRoute, '/t/abc123');
    expect(state.consumePendingRoute(), '/t/abc123');
    expect(state.pendingRoute, isNull);

    await state.setPendingRoute('https://evil.example/t/1');
    expect(state.pendingRoute, isNull);
    await state.setPendingRoute('//evil.example');
    expect(state.pendingRoute, isNull);
    await state.setPendingRoute('/p/player_1');
    expect(state.pendingRoute, '/p/player_1');
    expect(isAllowedPendingRoute('/invite/tok_abc'), isTrue);
    expect(isAllowedPendingRoute('/m/4821937'), isTrue);
    expect(isAllowedPendingRoute('/admin'), isFalse);
  });

  testWidgets('Welcome screen offers WhatsApp, email, guest and legal links', (tester) async {
    final state = AppState(CricketRepository());
    await state.load();
    await tester.pumpWidget(wrap(state, WelcomeScreen(v1Api: FakeV1Api())));

    expect(find.text('Continue with WhatsApp'), findsOneWidget);
    expect(find.text('Sign in with email'), findsOneWidget);
    expect(find.text('Browse as guest'), findsOneWidget);

    await tester.tap(find.text('Terms'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Terms of use'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('Browse as guest'));
    await tester.pump();
    expect(state.isGuest, isTrue);
  });

  testWidgets('Phone screen validates input and sends E.164 phone to the API', (tester) async {
    final state = AppState(CricketRepository());
    await state.load();
    final api = FakeV1Api();
    await tester.pumpWidget(wrap(state, PhoneScreen(v1Api: api)));

    expect(find.text('India (+91)'), findsOneWidget);
    await tester.tap(find.text('Send code'));
    await tester.pump();
    expect(find.text('Enter your phone number.'), findsOneWidget);
    expect(api.sentPhones, isEmpty);

    await tester.enterText(find.byType(TextField), '98765');
    await tester.tap(find.text('Send code'));
    await tester.pump();
    expect(find.text('Enter a valid phone number.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '9876543210');
    await tester.tap(find.text('Send code'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(api.sentPhones, ['+919876543210']);
    expect(find.textContaining('Enter the 6-digit code sent on WhatsApp to ********10'), findsOneWidget);

    api.sendError = const V1ApiException(
      'Please wait before requesting another code',
      code: 'OTP_COOLDOWN',
      status: 429,
      retryAfterSeconds: 42,
    );
    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Send code'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Please wait 42s before requesting another code.'), findsOneWidget);
  });

  testWidgets('OTP screen verifies the code and signs the user in', (tester) async {
    final state = AppState(CricketRepository());
    await state.load();
    final api = FakeV1Api(onboardingRequired: false);
    final now = DateTime.now().millisecondsSinceEpoch;
    final challenge = OtpChallenge(
      challengeId: 'otp_fake_1',
      phoneMasked: '********10',
      expiresAt: now + 300000,
      resendAt: now - 1000,
    );
    await tester.pumpWidget(wrap(state, OtpScreen(challenge: challenge, v1Api: api)));

    expect(find.byKey(const Key('otp-field')), findsOneWidget);
    expect(find.textContaining('********10'), findsOneWidget);
    expect(find.text('Resend code'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('otp-field')), '123456');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(state.isLoggedIn, isTrue);
    expect(state.accessToken, 'access_fake');
    expect(state.refreshToken, 'refresh_fake');
    expect(state.needsOnboarding, isFalse);
    expect(state.session?.id, 'u_fake');
  });

  testWidgets('OTP screen shows generic invalid-code error', (tester) async {
    final state = AppState(CricketRepository());
    await state.load();
    final api = FakeV1Api()
      ..verifyError = const V1ApiException('Invalid or expired code', code: 'OTP_INVALID', status: 400);
    final now = DateTime.now().millisecondsSinceEpoch;
    final challenge = OtpChallenge(
      challengeId: 'otp_fake_1',
      phoneMasked: '********10',
      expiresAt: now + 300000,
      resendAt: now + 30000,
    );
    await tester.pumpWidget(wrap(state, OtpScreen(challenge: challenge, v1Api: api)));
    expect(find.textContaining('Resend code in'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('otp-field')), '000000');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      find.text('Invalid or expired code. Try again or resend a new code.'),
      findsOneWidget,
    );
    expect(state.isLoggedIn, isFalse);
  });

  testWidgets('Profile setup requires terms, saves onboarding and continues', (tester) async {
    final state = AppState(CricketRepository());
    await state.load();
    final api = FakeV1Api();
    await state.signInWithV1(
      V1Session(
        accessToken: 'access_fake',
        refreshToken: 'refresh_fake',
        expiresIn: 900,
        user: const V1User(
          id: 'u_fake',
          name: 'Player',
          phoneE164: '+919876543210',
          onboardingCompleted: false,
        ),
        onboardingRequired: true,
      ),
    );
    await tester.pumpWidget(wrap(state, ProfileSetupScreen(v1Api: api)));

    expect(ProfileSetupScreen.suggestUsername('Asha Rao!', '+919876543210'), 'asha_rao_3210');
    await tester.enterText(find.byType(TextField).first, 'Asha Rao');
    await tester.pump();
    expect(find.text('asha_rao_3210'), findsOneWidget);

    await tester.tap(find.text('Save and continue'));
    await tester.pump();
    expect(find.textContaining('Please accept the Terms'), findsOneWidget);
    expect(api.completedNames, isEmpty);

    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(find.text('Save and continue'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(api.completedNames, ['Asha Rao']);
    expect(state.needsOnboarding, isFalse);
    expect(state.v1User?.username, 'asha_rao_3210');
    expect(find.text('Cricket profile'), findsOneWidget);

    // Optional cricket step can be skipped straight to finish.
    await tester.tap(find.text('Skip'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text("You're all set"), findsOneWidget);
  });

  testWidgets('Finish screen mentions the pending shared link', (tester) async {
    final state = AppState(CricketRepository());
    await state.load();
    await state.signInWithV1(
      const V1Session(
        accessToken: 'a',
        refreshToken: 'r',
        expiresIn: 900,
        user: V1User(id: 'u1', name: 'Asha', onboardingCompleted: true),
      ),
    );
    await state.setPendingRoute('/t/cup2027');
    await tester.pumpWidget(wrap(state, const FinishScreen()));
    expect(find.textContaining('link you opened'), findsOneWidget);
    expect(find.text('Continue'), findsOneWidget);
  });

  testWidgets('AuthGate shows Welcome then required Profile setup', (tester) async {
    final state = AppState(CricketRepository());
    await state.load();
    await tester.pumpWidget(wrap(state, const AuthGate()));
    expect(find.text('Continue with WhatsApp'), findsOneWidget);

    await state.signInWithV1(
      const V1Session(
        accessToken: 'a',
        refreshToken: 'r',
        expiresIn: 900,
        user: V1User(id: 'u1', name: 'Player', onboardingCompleted: false),
        onboardingRequired: true,
      ),
    );
    await tester.pump();
    expect(find.text('Your profile'), findsOneWidget);
  });

  test('AppState persists and restores a v1 session', () async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(CricketRepository());
    await state.load();
    await state.signInWithV1(
      const V1Session(
        accessToken: 'access_1',
        refreshToken: 'refresh_1',
        expiresIn: 900,
        user: V1User(id: 'u_1', name: 'Asha', phoneE164: '+919876543210', onboardingCompleted: true),
      ),
    );
    final reloaded = AppState(CricketRepository());
    await reloaded.load();
    expect(reloaded.isLoggedIn, isTrue);
    expect(reloaded.accessToken, 'access_1');
    expect(reloaded.session?.name, 'Asha');
    expect(reloaded.needsOnboarding, isFalse);
    await reloaded.clearLocalData();
    expect(reloaded.isLoggedIn, isFalse);
    expect(reloaded.accessToken, isEmpty);
  });

  test('V1Api maps payloads, headers and error envelopes', () async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path.endsWith('/auth/otp/send')) {
        return http.Response(
          jsonEncode({
            'ok': true,
            'challengeId': 'otp_x',
            'phoneMasked': '*******10',
            'expiresAt': 1000,
            'resendAt': 2000,
          }),
          202,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.url.path.endsWith('/auth/otp/verify')) {
        return http.Response(
          jsonEncode({
            'error': {
              'code': 'OTP_COOLDOWN',
              'message': 'Please wait before requesting another code',
              'requestId': 'r1',
              'details': {'retryAfterSeconds': 17},
            },
          }),
          429,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.url.path.endsWith('/auth/onboarding')) {
        return http.Response(
          jsonEncode({
            'user': {
              'id': 'u1',
              'name': 'Asha',
              'username': 'asha',
              'onboardingCompleted': true,
              'termsVersion': 'v1',
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('{}', 404, headers: {'content-type': 'application/json'});
    });
    final api = V1Api(client: client, baseUrl: 'https://api.example.test/');

    final challenge = await api.sendOtp(phone: '+919876543210');
    expect(challenge.challengeId, 'otp_x');
    expect(requests.first.url.toString(), 'https://api.example.test/api/v1/auth/otp/send');
    expect(jsonDecode(requests.first.body)['phone'], '+919876543210');

    await expectLater(
      () => api.verifyOtp(challengeId: 'otp_x', code: '123456'),
      throwsA(
        isA<V1ApiException>()
            .having((e) => e.code, 'code', 'OTP_COOLDOWN')
            .having((e) => e.retryAfterSeconds, 'retryAfter', 17),
      ),
    );

    final user = await api.completeOnboarding(
      accessToken: 'token_abc',
      name: 'Asha',
      username: 'asha',
    );
    expect(user.onboardingCompleted, isTrue);
    expect(requests.last.headers['authorization'], 'Bearer token_abc');
    expect(jsonDecode(requests.last.body)['username'], 'asha');
  });
}
