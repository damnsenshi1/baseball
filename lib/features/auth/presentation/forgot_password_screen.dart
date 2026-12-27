import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/design/bb.dart';
import '../../../screens/auth_screen.dart' show enterApp;
import '../../profile/data/profile_repository.dart';
import '../data/auth_repository.dart';
import '../helpers/auth_error_mapper.dart';
import '../helpers/auth_validators.dart';
import 'code_field.dart';

/// Şifre yenileme: e-posta, gelen kod ve yeni şifre. [email] doluysa kod hemen gönderilir.
class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key, this.email = ''});
  final String email;
  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  late final _email = TextEditingController(text: widget.email);
  final _code = TextEditingController(), _password = TextEditingController();
  bool _busy = false, _sent = false, _verified = false, _hidden = true;
  String? _emailError, _codeError, _passwordError;

  @override
  void initState() {
    super.initState();
    if (widget.email.contains('@')) WidgetsBinding.instance.addPostFrameCallback((_) => _send());
  }

  @override
  void dispose() {
    for (final c in [_email, _code, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _send() async {
    final email = _email.text.trim(), error = AuthValidators.validateEmail(email);
    setState(() => _emailError = error);
    if (error != null || _busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(authRepositoryProvider).resetPassword(email);
      if (mounted) setState(() => (_sent = true, _codeError = null));
    } catch (e) {
      if (mounted) setState(() => _sent ? _codeError = AuthErrorMapper.map(e) : _emailError = AuthErrorMapper.map(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    setState(() {
      _codeError = _verified || _code.text.length >= 6 ? null : 'Kodun tamamını yaz.';
      _passwordError = AuthValidators.validatePassword(_password.text);
    });
    if (_busy || _codeError != null || _passwordError != null) return;
    setState(() => _busy = true);
    final auth = ref.read(authRepositoryProvider), signedIn = auth.currentSession != null;
    try {
      // Kod bir kez geçerlidir; şifre kabul edilmezse yeniden kod istenmez.
      if (!_verified) {
        await auth.confirmRecovery(_email.text.trim(), _code.text);
        if (mounted) setState(() => _verified = true);
      }
    } catch (e) {
      if (mounted) setState(() => (_busy = false, _codeError = AuthErrorMapper.map(e)));
      return;
    }
    try {
      await auth.setPassword(_password.text);
      if (!mounted) return;
      showMessage(context, 'Şifren yenilendi.');
      signedIn && context.canPop() ? context.pop() : await enterApp(context, ref.read(profileRepositoryProvider));
    } catch (e) {
      if (mounted) setState(() => _passwordError = AuthErrorMapper.map(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: const PageHeader(title: 'Şifreni yenile'),
        body: ListView(padding: const EdgeInsets.fromLTRB(24, 16, 24, 24), children: [
          Text(
            _sent ? '${_email.text.trim()} kayıtlıysa bir kod gönderdik. Gelen kutunda yoksa istenmeyen klasörüne bak.' : 'Hesabının e-postasını yaz, sana bir kod gönderelim.',
            style: const TextStyle(fontSize: 17),
          ),
          const SizedBox(height: 22),
          if (!_sent) ...[
            TextField(
              controller: _email,
              autofocus: widget.email.isEmpty,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              onSubmitted: (_) => _send(),
              decoration: InputDecoration(labelText: 'E-posta', errorText: _emailError, errorMaxLines: 3),
            ),
            const SizedBox(height: 18),
          ] else ...[
            if (!_verified) ...[
              CodeField(controller: _code, enabled: !_busy, error: _codeError, onResend: _send),
              const SizedBox(height: 8),
            ],
            TextField(
              controller: _password,
              enabled: !_busy,
              obscureText: _hidden,
              enableSuggestions: false,
              autocorrect: false,
              autofillHints: const [AutofillHints.newPassword],
              onSubmitted: (_) => _save(),
              decoration: InputDecoration(
                labelText: 'Yeni şifre',
                helperText: 'En az 8 karakter; büyük ve küçük harf, rakam ve işaret.',
                helperMaxLines: 2,
                errorText: _passwordError,
                errorMaxLines: 3,
                suffixIcon: IconButton(tooltip: _hidden ? 'Şifreyi göster' : 'Şifreyi gizle', onPressed: () => setState(() => _hidden = !_hidden), icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined)),
              ),
            ),
            const SizedBox(height: 22),
          ],
          SizedBox(
            height: 54,
            child: FilledButton(
              onPressed: _busy ? null : (_sent ? _save : _send),
              child: _busy ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.4)) : Text(_sent ? 'Şifremi kaydet' : 'Kod gönder'),
            ),
          ),
        ]),
      );
}
