import 'package:flutter/material.dart';

import '../data/discovery_api.dart';
import '../data/friendly_error.dart';
import '../data/v1_api.dart';
import '../data/v1_auth_retry.dart';
import '../state/app_state.dart';
import 'theme.dart';
import 'username_field.dart';

/// Edits the signed-in player's name, username and email. It owns its text
/// controllers, so they live until the closing animation has finished.
class EditProfileSheet extends StatefulWidget {
  const EditProfileSheet({super.key, required this.state, this.v1Api});

  final AppState state;
  final V1Api? v1Api;

  @override
  State<EditProfileSheet> createState() => _EditProfileSheetState();
}

class _EditProfileSheetState extends State<EditProfileSheet> {
  late final V1Api _api = widget.v1Api ?? V1Api();
  late final V1User? _user = widget.state.v1User;
  late final _name = TextEditingController(text: widget.state.userName);
  late final _username = TextEditingController(text: _user?.username ?? '');
  late final _email = TextEditingController(text: widget.state.email);
  late final _phone = TextEditingController(text: widget.state.phone);
  bool _saving = false;
  String? _error;
  String? _usernameError;
  String? _emailError;

  /// Accounts made with WhatsApp keep their profile on the server. Older
  /// email accounts can only change their name and phone here.
  bool get _isPhoneAccount => _user != null;

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    _email.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _name.text.trim();
    final username = _username.text.trim();
    final email = _email.text.trim();
    setState(() {
      _error = name.length < 2 ? 'Enter your full name.' : null;
      _usernameError =
          _isPhoneAccount && !UsernameField.pattern.hasMatch(username)
          ? UsernameField.formatMessage
          : null;
      _emailError = _isPhoneAccount ? validateEmail(email) : null;
    });
    if (_error != null || _usernameError != null || _emailError != null) return;

    setState(() => _saving = true);
    final state = widget.state;
    try {
      if (_isPhoneAccount) {
        final user = await withV1AuthRetry(
          state,
          (token) => _api.updateMe(
            accessToken: token,
            name: name,
            username: username,
            email: email,
          ),
        );
        await state.completeV1Onboarding(user);
      } else {
        final token = state.session?.token;
        if (token != null) {
          await DiscoveryApi().updateCricketProfile(token, {'name': name});
        }
        await state.setUserName(name);
        await state.setPhone(_phone.text);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      final message = friendlyError(error, 'Could not save your profile.');
      final code = error is V1ApiException ? error.code : '';
      setState(() {
        _saving = false;
        if (code == 'USERNAME_TAKEN') {
          _usernameError = message;
        } else if (code == 'EMAIL_TAKEN') {
          _emailError = message;
        } else {
          _error = message;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Your Cricket Profile',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _name,
                enabled: !_saving,
                textCapitalization: TextCapitalization.words,
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                decoration: const InputDecoration(labelText: 'Display name'),
              ),
              if (_isPhoneAccount) ...[
                const SizedBox(height: 12),
                UsernameField(
                  controller: _username,
                  current: _user!.username,
                  enabled: !_saving,
                  serverError: _usernameError,
                  check: (value) => _api.checkUsername(
                    value,
                    name: _name.text,
                    accessToken: widget.state.accessToken,
                  ),
                  onEdited: () {
                    if (_usernameError != null) {
                      setState(() => _usernameError = null);
                    }
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('email-field'),
                  controller: _email,
                  enabled: !_saving,
                  autocorrect: false,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  onChanged: (_) {
                    if (_emailError != null) setState(() => _emailError = null);
                  },
                  decoration: InputDecoration(
                    labelText: 'Email *',
                    errorText: _emailError,
                    errorMaxLines: 2,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: _phone,
                enabled: !_isPhoneAccount && !_saving,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(
                  labelText: 'Phone number',
                  helperText: _isPhoneAccount ? 'Verified on WhatsApp' : null,
                ),
              ),
              if (!_isPhoneAccount && widget.state.email.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  'Email: ${widget.state.email}',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: TextStyle(fontSize: 12, color: AppColors.red),
                ),
              ],
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _saving
                          ? null
                          : () => Navigator.of(context).pop(false),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: _saving ? null : _save,
                      child: Text(_saving ? 'Saving…' : 'Save'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
