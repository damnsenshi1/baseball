import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/auth_repository.dart';
import '../helpers/auth_error_mapper.dart';
import '../helpers/auth_validators.dart';

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  ConsumerState<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _emailController = TextEditingController();
  bool _isLoading = false;
  String? _message;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Şifremi Unuttum')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 24),
              const Text(
                'Şifre sıfırlama için kayıtlı e-posta adresinizi girin.',
                style: TextStyle(color: Colors.grey),
              ),
              const SizedBox(height: 18),
              TextField(
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'E-posta',
                  prefixIcon: Icon(Icons.email_outlined),
                ),
              ),
              const SizedBox(height: 18),
              if (_message != null)
                Text(
                  _message!,
                  style: TextStyle(
                    color: _message!.contains('gönderildi')
                        ? Colors.green
                        : Colors.red,
                  ),
                ),
              const Spacer(),
              SizedBox(
                height: 54,
                child: FilledButton(
                  onPressed: _isLoading
                      ? null
                      : () async {
                          final email = _emailController.text.trim();
                          final emailError = AuthValidators.validateEmail(
                            email,
                          );
                          if (emailError != null) {
                            setState(() => _message = emailError);
                            return;
                          }
                          setState(() {
                            _isLoading = true;
                            _message = null;
                          });
                          try {
                            await ref
                                .read(authRepositoryProvider)
                                .resetPassword(email);
                            setState(() {
                              _message =
                                  'Şifre sıfırlama e-postası gönderildi. Gelen kutunuzu kontrol edin.';
                            });
                          } catch (error) {
                            setState(() {
                              _message = AuthErrorMapper.map(error);
                            });
                          } finally {
                            setState(() => _isLoading = false);
                          }
                        },
                  child: _isLoading
                      ? const CircularProgressIndicator(color: Colors.white)
                      : const Text('Sıfırlama e-postası gönder'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
