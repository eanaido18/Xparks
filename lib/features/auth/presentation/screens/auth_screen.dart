import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xparks/core/constants/app_colors.dart';
import 'package:xparks/core/errors/failures.dart';
import 'package:xparks/features/auth/presentation/providers/auth_providers.dart';

/// Email/Password + Google sign-in, with an explicit "Continue as guest" path.
class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key, this.onDone});

  /// Called after a successful sign-in or when the user continues as guest.
  final VoidCallback? onDone;

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _displayName = TextEditingController();
  bool _isSignUp = false;
  String? _info;

  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _displayName.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _info = null);
    final controller = ref.read(authControllerProvider.notifier);
    final user = _isSignUp
        ? await controller.signUpWithEmail(
            _email.text,
            _password.text,
            displayName: _displayName.text,
          )
        : await controller.signInWithEmail(_email.text, _password.text);
    if (!mounted || user == null) return;
    if (user.isGuest) {
      setState(() => _info = 'Check your e-mail to confirm your account, then sign in.');
      return;
    }
    widget.onDone?.call();
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    final busy = authState.isLoading;
    final error = switch (authState) {
      AsyncError(:final error) => error is Failure ? error.message : '$error',
      _ => null,
    };

    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _isSignUp ? 'Create your Xparks account' : 'Sign in to Xparks',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Sync your watchlist, drawings and paper trades across devices.',
                    style: TextStyle(color: AppColors.textMuted),
                  ),
                  const SizedBox(height: 24),
                  if (_isSignUp) ...[
                    TextFormField(
                      controller: _displayName,
                      decoration: const InputDecoration(labelText: 'Display name (optional)'),
                      textInputAction: TextInputAction.next,
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextFormField(
                    controller: _email,
                    decoration: const InputDecoration(labelText: 'Email'),
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    textInputAction: TextInputAction.next,
                    validator: (v) => _emailPattern.hasMatch(v?.trim() ?? '')
                        ? null
                        : 'Enter a valid email',
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _password,
                    decoration: const InputDecoration(labelText: 'Password'),
                    obscureText: true,
                    autofillHints: [
                      _isSignUp ? AutofillHints.newPassword : AutofillHints.password,
                    ],
                    onFieldSubmitted: (_) => busy ? null : _submit(),
                    validator: (v) => (v ?? '').length >= 6
                        ? null
                        : 'Use at least 6 characters',
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 12),
                    Text(error, style: const TextStyle(color: AppColors.bearish)),
                  ],
                  if (_info != null) ...[
                    const SizedBox(height: 12),
                    Text(_info!, style: const TextStyle(color: AppColors.bullish)),
                  ],
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: busy ? null : _submit,
                    child: Text(_isSignUp ? 'Create account' : 'Sign in'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: busy
                        ? null
                        : () => ref.read(authControllerProvider.notifier).signInWithGoogle(),
                    icon: const Icon(Icons.account_circle_outlined),
                    label: const Text('Continue with Google'),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => setState(() {
                              _isSignUp = !_isSignUp;
                              _info = null;
                            }),
                    child: Text(
                      _isSignUp
                          ? 'Already have an account? Sign in'
                          : 'New here? Create an account',
                    ),
                  ),
                  const Divider(height: 32),
                  TextButton(
                    onPressed: busy ? null : widget.onDone,
                    child: const Text('Continue as guest'),
                  ),
                  const Text(
                    'Guest data stays on this device and moves to your account when you sign in.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textMuted, fontSize: 12),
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
