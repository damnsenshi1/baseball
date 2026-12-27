import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/bb.dart';
import '../data/auth_repository.dart';
import '../helpers/auth_error_mapper.dart';
import '../helpers/auth_validators.dart';

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});
  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _email = TextEditingController();
  bool _busy = false, _sent = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final email = _email.text.trim();
    final error = AuthValidators.validateEmail(email);
    setState(() => _error = error);
    if (error != null || _busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(authRepositoryProvider).resetPassword(email);
      if (mounted) setState(() => _sent = true);
    } catch (e) {
      if (mounted) setState(() => _error = AuthErrorMapper.map(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: const PageHeader(title: 'Şifremi unuttum'),
        body: ListView(padding: const EdgeInsets.fromLTRB(24, 16, 24, 24), children: [
          Text(
            _sent
                ? '${_email.text.trim()} adresi kayıtlıysa şifre yenileme bağlantısı gönderildi. Gelen kutunda yoksa istenmeyen klasörüne bak.'
                : 'Hesabının e-postasını yaz, yeni şifre bağlantısını gönderelim.',
            style: const TextStyle(fontSize: 17),
          ),
          const SizedBox(height: 22),
          if (!_sent) ...[
            TextField(
              controller: _email,
              autofocus: true,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              onSubmitted: (_) => _send(),
              decoration: InputDecoration(labelText: 'E-posta', errorText: _error),
            ),
            const SizedBox(height: 18),
          ],
          SizedBox(
            height: 54,
            child: FilledButton(
              onPressed: _busy ? null : (_sent ? () => Navigator.maybePop(context) : _send),
              child: _busy ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.4)) : Text(_sent ? 'Girişe dön' : 'Bağlantı gönder'),
            ),
          ),
        ]),
      );
}
