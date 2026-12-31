import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/v1_api.dart';
import '../data/v1_auth_retry.dart';
import '../state/app_state.dart';
import 'login_screen.dart';
import 'theme.dart';
import 'username_field.dart';

/// Welcome / entry screen shown to signed-out users. Keeps email/OBS login as a
/// secondary path for existing accounts while WhatsApp OTP becomes the default.
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key, this.v1Api});

  final V1Api? v1Api;

  Future<void> _showLegal(BuildContext context, String title, String body) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(body)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final state = AppScope.of(context);
    return Scaffold(
      backgroundColor: AppColors.iosBg,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 32, 22, 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: Image.asset(
                        'assets/branding/logo.png',
                        width: 82,
                        height: 82,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'ActiScore',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.8,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Score. Stream. Share.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 28),
                  SizedBox(
                    height: 52,
                    child: FilledButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => PhoneScreen(v1Api: v1Api),
                        ),
                      ),
                      icon: const Icon(Icons.chat_bubble_outline_rounded),
                      label: const Text('Continue with WhatsApp'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 48,
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const LoginScreen()),
                      ),
                      child: const Text('Sign in with email'),
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextButton(
                    onPressed: state.continueAsGuest,
                    child: const Text('Browse as guest'),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 4,
                    children: [
                      TextButton(
                        onPressed: () => _showLegal(
                          context,
                          'Terms of use',
                          'Use ActiScore fairly and respectfully. You are responsible for the '
                              'content you post and the matches you score. Do not share '
                              'verification codes. Full terms are published by the operator.',
                        ),
                        child: const Text('Terms'),
                      ),
                      TextButton(
                        onPressed: () => _showLegal(
                          context,
                          'Privacy',
                          'We store your verified phone number, profile details and cricket '
                              'activity to run the service. Your phone number is never shown '
                              'publicly. You can update or delete your account from Settings.',
                        ),
                        child: const Text('Privacy'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Phone number entry with a small country-code picker (India +91 default).
class PhoneScreen extends StatefulWidget {
  const PhoneScreen({super.key, this.v1Api});

  final V1Api? v1Api;

  static const countries = <String, String>{
    'India (+91)': '91',
    'United States (+1)': '1',
    'United Kingdom (+44)': '44',
    'Australia (+61)': '61',
    'UAE (+971)': '971',
  };

  static String? validate(String dialCode, String raw) {
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return 'Enter your phone number.';
    final full = digits.length == 10 ? '$dialCode$digits' : digits;
    if (full.length < 8 || full.length > 15) {
      return 'Enter a valid phone number.';
    }
    return null;
  }

  @override
  State<PhoneScreen> createState() => _PhoneScreenState();
}

class _PhoneScreenState extends State<PhoneScreen> {
  final _phone = TextEditingController();
  String _country = 'India (+91)';
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_loading) return;
    final dial = PhoneScreen.countries[_country] ?? '91';
    final problem = PhoneScreen.validate(dial, _phone.text);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final api = widget.v1Api ?? V1Api();
    try {
      final digits = _phone.text.replaceAll(RegExp(r'\D'), '');
      final phone = digits.length == 10 ? '+$dial$digits' : '+$digits';
      final challenge = await api.sendOtp(phone: phone);
      if (!mounted) return;
      setState(() => _loading = false);
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => OtpScreen(challenge: challenge, v1Api: api),
        ),
      );
    } on V1ApiException catch (error) {
      if (!mounted) return;
      final wait = error.retryAfterSeconds;
      setState(() {
        _loading = false;
        _error = wait != null
            ? 'Please wait ${wait}s before requesting another code.'
            : error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not send the code. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Your phone')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'We will send a 6-digit verification code on WhatsApp.',
                style: TextStyle(fontSize: 14, height: 1.4),
              ),
              const SizedBox(height: 6),
              Text(
                'Standard message and data rates may apply. By continuing you agree to the Terms and Privacy policy.',
                style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 20),
              DropdownButtonFormField<String>(
                initialValue: _country,
                items: [
                  for (final entry in PhoneScreen.countries.entries)
                    DropdownMenuItem(value: entry.key, child: Text(entry.key)),
                ],
                onChanged: _loading
                    ? null
                    : (value) {
                        if (value != null) setState(() => _country = value);
                      },
                decoration: const InputDecoration(labelText: 'Country'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.done,
                maxLength: 15,
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9 ]'))],
                onSubmitted: (_) => _submit(),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                decoration: InputDecoration(
                  labelText: 'Phone number',
                  prefixText: '+${PhoneScreen.countries[_country]} ',
                  counterText: '',
                  prefixIcon: const Icon(Icons.phone_iphone_rounded),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: TextStyle(fontSize: 12, color: AppColors.red),
                ),
              ],
              const SizedBox(height: 20),
              SizedBox(
                height: 52,
                child: FilledButton(
                  onPressed: _loading ? null : _submit,
                  child: _loading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Send code'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// OTP entry with resend countdown, paste support and server verification.
class OtpScreen extends StatefulWidget {
  const OtpScreen({super.key, required this.challenge, this.v1Api});

  final OtpChallenge challenge;
  final V1Api? v1Api;

  @override
  State<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends State<OtpScreen> {
  final _code = TextEditingController();
  late OtpChallenge _challenge;
  Timer? _timer;
  int _secondsLeft = 0;
  bool _loading = false;
  bool _resending = false;
  String? _error;

  V1Api get _api => widget.v1Api ?? V1Api();

  @override
  void initState() {
    super.initState();
    _challenge = widget.challenge;
    _startCountdown();
  }

  void _startCountdown() {
    _timer?.cancel();
    _secondsLeft = _challenge.resendSecondsFromNow();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_secondsLeft <= 1) {
        timer.cancel();
        setState(() => _secondsLeft = 0);
      } else {
        setState(() => _secondsLeft -= 1);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    if (_loading) return;
    final code = _code.text.replaceAll(RegExp(r'\D'), '');
    if (code.length != 6) {
      setState(() => _error = 'Enter the 6-digit code.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final session = await _api.verifyOtp(
        challengeId: _challenge.challengeId,
        code: code,
      );
      if (!mounted) return;
      final state = AppScope.of(context);
      await state.signInWithV1(session);
      if (!mounted) return;
      if (session.onboardingRequired) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(
            builder: (_) => ProfileSetupScreen(v1Api: _api),
          ),
          (route) => route.isFirst,
        );
      } else {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } on V1ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.code == 'OTP_INVALID'
            ? 'Invalid or expired code. Try again or resend a new code.'
            : error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not verify the code. Please try again.';
      });
    }
  }

  Future<void> _resend() async {
    if (_resending || _secondsLeft > 0) return;
    setState(() {
      _resending = true;
      _error = null;
    });
    try {
      final next = await _api.resendOtp(challengeId: _challenge.challengeId);
      if (!mounted) return;
      setState(() {
        _challenge = next;
        _resending = false;
        _code.clear();
      });
      _startCountdown();
    } on V1ApiException catch (error) {
      if (!mounted) return;
      final wait = error.retryAfterSeconds;
      setState(() {
        _resending = false;
        _error = wait != null
            ? 'Please wait ${wait}s before resending.'
            : error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _resending = false;
        _error = 'Could not resend the code. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Verify your number'),
        actions: [
          TextButton(
            onPressed: _loading ? null : () => Navigator.of(context).pop(),
            child: const Text('Change'),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Enter the 6-digit code sent on WhatsApp to ${_challenge.phoneMasked}.',
                style: const TextStyle(fontSize: 14, height: 1.4),
              ),
              const SizedBox(height: 6),
              Text(
                'The code is valid for 5 minutes. You can try up to 5 times.',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 20),
              TextField(
                key: const Key('otp-field'),
                controller: _code,
                autofocus: true,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                maxLength: 6,
                style: const TextStyle(
                  fontSize: 26,
                  letterSpacing: 12,
                  fontWeight: FontWeight.w800,
                  fontFamily: AppFonts.mono,
                ),
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (value) {
                  if (_error != null) setState(() => _error = null);
                  if (value.length == 6) _verify();
                },
                onSubmitted: (_) => _verify(),
                decoration: const InputDecoration(
                  counterText: '',
                  hintText: '••••••',
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: TextStyle(fontSize: 12, color: AppColors.red),
                ),
              ],
              const SizedBox(height: 18),
              SizedBox(
                height: 52,
                child: FilledButton(
                  onPressed: _loading ? null : _verify,
                  child: _loading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Verify'),
                ),
              ),
              const SizedBox(height: 10),
              Center(
                child: TextButton(
                  onPressed: (_resending || _secondsLeft > 0) ? null : _resend,
                  child: Text(
                    _secondsLeft > 0
                        ? 'Resend code in ${_secondsLeft}s'
                        : (_resending ? 'Sending…' : 'Resend code'),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Center(
                child: Text(
                  'Never share this code. ActiScore will never ask for it on a call.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Required onboarding step: full name, unique username, email and terms.
class ProfileSetupScreen extends StatefulWidget {
  const ProfileSetupScreen({super.key, this.v1Api, this.usernameNumber});

  final V1Api? v1Api;

  /// Number put after the name in the generated username. Random when null; it
  /// is not taken from the phone number because usernames are public.
  final String? usernameNumber;

  /// `Asha Rao` and `4821` become `asha_rao_4821`.
  static String suggestUsername(String name, String number) {
    final base = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final digits = number.replaceAll(RegExp(r'\D'), '');
    final suffix = digits.length >= 4 ? digits.substring(digits.length - 4) : '';
    var candidate = base.isEmpty ? 'player' : base;
    // Leave room for the number so a long name does not push it out.
    if (candidate.length > 19) {
      candidate = candidate.substring(0, 19).replaceAll(RegExp(r'_+$'), '');
    }
    if (suffix.isNotEmpty) candidate = '${candidate}_$suffix';
    if (candidate.length > 24) candidate = candidate.substring(0, 24);
    while (candidate.length < 3) {
      candidate = '${candidate}1';
    }
    return candidate;
  }

  @override
  State<ProfileSetupScreen> createState() => _ProfileSetupScreenState();
}

class _ProfileSetupScreenState extends State<ProfileSetupScreen> {
  final _name = TextEditingController();
  final _username = TextEditingController();
  final _email = TextEditingController();
  late final String _number =
      widget.usernameNumber ?? '${1000 + Random().nextInt(9000)}';
  late final V1Api _api = widget.v1Api ?? V1Api();
  String? _usernameError;
  String? _emailError;
  bool _terms = false;
  bool _usernameEdited = false;
  bool _loading = false;
  bool _initialised = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialised) return;
    _initialised = true;
    final user = AppScope.of(context).v1User;
    if (user != null) {
      if (user.name.isNotEmpty && user.name != 'Player') _name.text = user.name;
      if (!isPlaceholderEmail(user.email)) _email.text = user.email;
      // A new account starts with a stand-in such as user_4f9a1c.
      final chosen =
          user.username.isNotEmpty &&
          !RegExp(
            r'^user_([0-9a-f]{6}|\d{1,6}_[0-9a-f]{4})$',
          ).hasMatch(user.username);
      if (chosen) {
        _username.text = user.username;
        _usernameEdited = true;
      } else {
        _username.text = ProfileSetupScreen.suggestUsername(
          _name.text,
          _number,
        );
      }
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_loading) return;
    final name = _name.text.trim();
    final username = _username.text.trim().toLowerCase();
    final email = _email.text.trim();
    if (name.length < 2) {
      setState(() => _error = 'Enter your full name.');
      return;
    }
    if (!UsernameField.pattern.hasMatch(username)) {
      setState(() => _usernameError = UsernameField.formatMessage);
      return;
    }
    final emailProblem = validateEmail(email);
    if (emailProblem != null) {
      setState(() => _emailError = emailProblem);
      return;
    }
    if (!_terms) {
      setState(() => _error = 'Please accept the Terms and Privacy policy to continue.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
    });
    final state = AppScope.of(context);
    try {
      final user = await withV1AuthRetry(
        state,
        (token) => _api.completeOnboarding(
          accessToken: token,
          name: name,
          username: username,
          email: email,
        ),
      );
      await state.completeV1Onboarding(user);
      if (!mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => CricketSetupScreen(v1Api: widget.v1Api),
        ),
      );
    } on V1ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        switch (error.code) {
          case 'USERNAME_TAKEN':
            _usernameError = UsernameField.takenMessage;
          case 'EMAIL_TAKEN':
            _emailError = error.message;
          default:
            _error = error.message;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not save your profile. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Your profile'),
        automaticallyImplyLeading: false,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Tell us who you are. This is shown on scorecards and teams.',
                style: TextStyle(fontSize: 13.5, height: 1.4),
              ),
              const SizedBox(height: 18),
              TextField(
                controller: _name,
                enabled: !_loading,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.name],
                maxLength: 80,
                onChanged: (value) {
                  if (_error != null) setState(() => _error = null);
                  if (!_usernameEdited) {
                    setState(() => _usernameError = null);
                    _username.text = ProfileSetupScreen.suggestUsername(
                      value,
                      _number,
                    );
                  }
                },
                decoration: const InputDecoration(
                  labelText: 'Full name',
                  counterText: '',
                  prefixIcon: Icon(Icons.person_outline_rounded),
                ),
              ),
              const SizedBox(height: 12),
              UsernameField(
                controller: _username,
                enabled: !_loading,
                autoGenerated: !_usernameEdited,
                serverError: _usernameError,
                helperText:
                    'Made from your name. You can change it now or later in your profile.',
                check: (value) => _api.checkUsername(
                  value,
                  name: _name.text,
                  accessToken: AppScope.of(context).accessToken,
                ),
                // Clearing the box, or typing the app's own suggestion back,
                // hands the choice back to the app.
                onEdited: () => setState(() {
                  final text = _username.text;
                  _usernameEdited =
                      text.isNotEmpty &&
                      text !=
                          ProfileSetupScreen.suggestUsername(
                            _name.text,
                            _number,
                          );
                  _usernameError = null;
                  _error = null;
                }),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('email-field'),
                controller: _email,
                enabled: !_loading,
                autocorrect: false,
                keyboardType: TextInputType.emailAddress,
                // The phone offers the email saved in Google or iCloud.
                autofillHints: const [AutofillHints.email],
                onChanged: (_) {
                  if (_emailError != null) setState(() => _emailError = null);
                },
                decoration: InputDecoration(
                  labelText: 'Email *',
                  prefixIcon: const Icon(Icons.mail_outline_rounded),
                  errorText: _emailError,
                  errorMaxLines: 2,
                ),
              ),
              const SizedBox(height: 12),
              CheckboxListTile(
                value: _terms,
                onChanged: (value) => setState(() {
                  _terms = value ?? false;
                  if (_error != null) _error = null;
                }),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text(
                  'I agree to the Terms of use and Privacy policy (v1).',
                  style: TextStyle(fontSize: 12.5),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 6),
                Text(
                  _error!,
                  style: TextStyle(fontSize: 12, color: AppColors.red),
                ),
              ],
              const SizedBox(height: 16),
              SizedBox(
                height: 52,
                child: FilledButton(
                  onPressed: _loading ? null : _submit,
                  child: _loading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Save and continue'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Optional cricket profile step. Never blocks the rest of onboarding.
class CricketSetupScreen extends StatefulWidget {
  const CricketSetupScreen({super.key, this.v1Api});

  final V1Api? v1Api;

  @override
  State<CricketSetupScreen> createState() => _CricketSetupScreenState();
}

class _CricketSetupScreenState extends State<CricketSetupScreen> {
  static const roles = ['Batter', 'Bowler', 'All-rounder', 'Wicket-keeper'];
  static const battingStyles = ['Right hand', 'Left hand'];
  static const bowlingStyles = [
    'Right-arm fast',
    'Right-arm medium',
    'Left-arm medium',
    'Off spin',
    'Leg spin',
  ];

  String? _role;
  String? _batting;
  String? _bowling;
  final _city = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _city.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('cricket_role', _role ?? '');
      await prefs.setString('cricket_batting_style', _batting ?? '');
      await prefs.setString('cricket_bowling_style', _bowling ?? '');
      await prefs.setString('cricket_city', _city.text.trim());
    } catch (_) {
      // Optional local preferences only.
    }
    if (!mounted) return;
    setState(() => _saving = false);
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const FinishScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Cricket profile'),
        automaticallyImplyLeading: false,
        actions: [
          TextButton(onPressed: _finish, child: const Text('Skip')),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Optional — helps teammates and organisers find you. You can add this later.',
                style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _role,
                items: [
                  for (final role in roles)
                    DropdownMenuItem(value: role, child: Text(role)),
                ],
                onChanged: (value) => setState(() => _role = value),
                decoration: const InputDecoration(labelText: 'Playing role'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _batting,
                items: [
                  for (final style in battingStyles)
                    DropdownMenuItem(value: style, child: Text(style)),
                ],
                onChanged: (value) => setState(() => _batting = value),
                decoration: const InputDecoration(labelText: 'Batting style'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _bowling,
                items: [
                  for (final style in bowlingStyles)
                    DropdownMenuItem(value: style, child: Text(style)),
                ],
                onChanged: (value) => setState(() => _bowling = value),
                decoration: const InputDecoration(labelText: 'Bowling style'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _city,
                textCapitalization: TextCapitalization.words,
                maxLength: 80,
                decoration: const InputDecoration(
                  labelText: 'City',
                  counterText: '',
                  prefixIcon: Icon(Icons.location_city_rounded),
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                height: 52,
                child: FilledButton(
                  onPressed: _saving ? null : _finish,
                  child: const Text('Continue'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Final onboarding step: routes the user home (or to the pending deep link).
class FinishScreen extends StatelessWidget {
  const FinishScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final state = AppScope.of(context);
    final pending = state.pendingRoute;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    Icons.check_circle_rounded,
                    size: 64,
                    color: AppColors.limeVolt,
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    "You're all set",
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    pending != null
                        ? 'Your account is ready. We will take you to the link you opened.'
                        : 'Follow teams and players, create a team, or start scoring a match.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    height: 52,
                    child: FilledButton(
                      onPressed: () => Navigator.of(context).popUntil(
                        (route) => route.isFirst,
                      ),
                      child: Text(pending != null ? 'Continue' : 'Go to ActiScore'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
