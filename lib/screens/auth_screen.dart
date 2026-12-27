import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../features/auth/data/auth_repository.dart';
import '../features/auth/helpers/auth_error_mapper.dart';
import '../features/auth/helpers/auth_validators.dart';
import '../features/auth/widgets/auth_error_message.dart';
import '../features/auth/widgets/baseball_password_field.dart';
import '../features/auth/widgets/password_strength_indicator.dart';
import '../features/auth/widgets/username_field.dart';
import '../features/profile/data/profile_repository.dart';
import '../features/moderation/sanction_screen.dart';
import '../core/media/profile_image_editor.dart';
import '../core/system_bars.dart';

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthState();
}

class _AuthState extends ConsumerState<AuthScreen> {
  bool register = false;
  bool _isLoading = false;
  String? _message;

  String? _emailError;
  String? _passwordError;
  String? _confirmPasswordError;
  String? _usernameError;
  String? _displayNameError;
  String? _usernameStatus;
  bool _checkingUsername = false;
  bool _usernameAvailable = false;
  bool rememberMe = true;
  ProfileImageSelection? avatarFile;
  ProfileImageSelection? coverFile;

  Timer? _usernameDebounce;
  StreamSubscription<AuthState>? _authSub;
  bool _waitingForGoogle = false;
  bool _routingOAuth = false;

  final email = TextEditingController();
  final password = TextEditingController();
  final username = TextEditingController();
  final displayName = TextEditingController();
  final confirmPassword = TextEditingController();

  @override
  void initState() {
    super.initState();
    _authSub = Supabase.instance.client.auth.onAuthStateChange.listen((event) {
      if (_waitingForGoogle && event.session != null) {
        unawaited(_completeGoogleSignIn());
      }
    });
    SharedPreferences.getInstance().then((p) {
      if (!mounted) return;
      setState(() {
        rememberMe = p.getBool('remember_me') ?? true;
        if (rememberMe) email.text = p.getString('remember_email') ?? '';
      });
    });
  }

  @override
  void dispose() {
    _usernameDebounce?.cancel();
    _authSub?.cancel();
    email.dispose();
    password.dispose();
    username.dispose();
    displayName.dispose();
    confirmPassword.dispose();
    super.dispose();
  }

  void _updateEmailError(String value) {
    setState(() {
      final v = value.trim();
      _emailError = register || v.contains('@')
          ? AuthValidators.validateEmail(v)
          : (v.replaceFirst(RegExp(r'^@'), '').length < 3
              ? 'E-posta veya kullanıcı adını yaz.'
              : null);
    });
  }

  void _updatePasswordError(String value) {
    setState(() {
      _passwordError = register
          ? AuthValidators.validatePassword(value)
          : (value.isEmpty ? 'Şifre boş olamaz.' : null);
      if (confirmPassword.text.isNotEmpty) {
        _confirmPasswordError = AuthValidators.validatePasswordConfirmation(
          value,
          confirmPassword.text,
        );
      }
    });
  }

  void _updateConfirmPasswordError(String value) {
    setState(() {
      _confirmPasswordError = AuthValidators.validatePasswordConfirmation(
        password.text,
        value,
      );
    });
  }

  void _updateUsernameError(String value) {
    setState(() {
      _usernameError = AuthValidators.validateUsername(value);
      _usernameStatus = null;
      _usernameAvailable = false;
    });
    _usernameDebounce?.cancel();
    final trimmed = value.trim();
    if (_usernameError != null || trimmed.length < 3) {
      return;
    }
    _usernameDebounce = Timer(const Duration(milliseconds: 500), () {
      _checkUsernameAvailability(trimmed);
    });
  }

  void _updateDisplayNameError(String value) {
    setState(() {
      _displayNameError = AuthValidators.validateDisplayName(value);
    });
  }

  Future<void> _checkUsernameAvailability(String value) async {
    final profileRepo = ref.read(profileRepositoryProvider);
    setState(() {
      _checkingUsername = true;
      _usernameStatus = null;
    });
    try {
      final available = await profileRepo.isUsernameAvailable(value);
      if (username.text.trim() != value) return;
      setState(() {
        _usernameAvailable = available;
        _usernameStatus = available
            ? 'Kullanıcı adı kullanılabilir.'
            : 'Bu kullanıcı adı zaten kullanılıyor.';
      });
    } catch (_) {
      if (username.text.trim() != value) return;
      setState(() {
        _usernameAvailable = false;
        _usernameStatus = 'Kullanıcı adı kontrol edilirken bir hata oluştu.';
      });
    } finally {
      if (username.text.trim() == value) {
        setState(() => _checkingUsername = false);
      }
    }
  }

  Future<void> _signInWithGoogle() async {
    if (_isLoading) return;
    setState(() {
      _isLoading = true;
      _message = null;
      _waitingForGoogle = true;
    });
    try {
      final launched = await ref.read(authRepositoryProvider).signInWithGoogle();
      if (!launched && mounted) {
        setState(() {
          _waitingForGoogle = false;
          _message = 'Google giriş ekranı açılamadı.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _waitingForGoogle = false;
          _message = AuthErrorMapper.map(error);
        });
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _completeGoogleSignIn() async {
    if (_routingOAuth || !mounted) return;
    _routingOAuth = true;
    try {
      final sanction = await activeBlockingSanction();
      if (!mounted) return;
      if (sanction != null) {
        context.go('/sanction', extra: sanction);
        return;
      }
      final profileData = await ref.read(profileRepositoryProvider).getCurrentProfile();
      if (!mounted) return;
      final onboardingCompleted = profileData?['onboarding_completed'] == true;
      context.go(onboardingCompleted ? '/home' : '/onboarding');
    } catch (_) {
      if (mounted) context.go('/onboarding');
    } finally {
      _waitingForGoogle = false;
      _routingOAuth = false;
    }
  }

  Future<void> _submit() async {
    _waitingForGoogle = false;
    setState(() {
      _message = null;
      _emailError = null;
      _passwordError = null;
      _confirmPasswordError = null;
      _usernameError = null;
      _displayNameError = null;
    });

    final authRepo = ref.read(authRepositoryProvider);
    final profileRepo = ref.read(profileRepositoryProvider);
    final emailText = email.text.trim();
    final passwordText = password.text;

    final emailError = register || emailText.contains('@') ? AuthValidators.validateEmail(emailText) : (emailText.length < 3 ? 'E-posta veya kullanıcı adını yaz.' : null);
    final passwordError = register
        ? AuthValidators.validatePassword(passwordText)
        : (passwordText.isEmpty ? 'Şifre boş olamaz.' : null);

    setState(() {
      _emailError = emailError;
      _passwordError = passwordError;
    });

    if (register) {
      final usernameText = username.text.trim();
      final displayNameText = displayName.text.trim();
      final confirmText = confirmPassword.text;

      final usernameError = AuthValidators.validateUsername(usernameText);
      final displayNameError = AuthValidators.validateDisplayName(
        displayNameText,
      );
      final confirmPasswordError = AuthValidators.validatePasswordConfirmation(
        passwordText,
        confirmText,
      );

      setState(() {
        _usernameError = usernameError;
        _displayNameError = displayNameError;
        _confirmPasswordError = confirmPasswordError;
      });

      if (emailError != null ||
          passwordError != null ||
          usernameError != null ||
          displayNameError != null ||
          confirmPasswordError != null) {
        setState(() => _message = 'Lütfen alanlardaki hataları düzeltin.');
        return;
      }
      if (!_usernameAvailable) {
        setState(
          () => _message = 'Lütfen kullanılabilir bir kullanıcı adı seçin.',
        );
        return;
      }

      setState(() => _isLoading = true);
      try {
        final response = await authRepo.signUp(
          email: emailText,
          password: passwordText,
          username: usernameText,
          displayName: displayNameText,
        );
        if (response.session == null && authRepo.currentSession == null) {
          setState(
            () => _message =
                'Kayıt tamamlandı. Lütfen e-postanı onaylayıp tekrar giriş yapın.',
          );
          return;
        }
        // Never rely on an old/demo profile row. Bind the form values to the
        // authenticated uid immediately after sign-up.
        await profileRepo.updateProfile(
          displayName: displayNameText,
          username: usernameText,
          bio: '',
          onboardingCompleted: false,
        );
        if (avatarFile != null && (response.session != null || authRepo.currentSession != null)) {
          try {
            final url = await profileRepo.uploadProfileImage(
              bytes: avatarFile!.bytes,
              extension: avatarFile!.extension,
              cover: false,
            );
            await profileRepo.updateProfile(
              displayName: displayNameText,
              username: usernameText,
              avatarUrl: url,
            );
          } catch (_) {}
        }
        if (coverFile != null && (response.session != null || authRepo.currentSession != null)) {
          try {
            final url=await profileRepo.uploadProfileImage(bytes:coverFile!.bytes,extension:coverFile!.extension,cover:true);
            await profileRepo.updateProfile(displayName:displayNameText,username:usernameText,coverUrl:url);
          } catch (_) {}
        }
        if (mounted) {
          context.go('/onboarding');
        }
      } catch (error) {
        setState(() => _message = AuthErrorMapper.map(error));
      } finally {
        setState(() => _isLoading = false);
      }
      return;
    }

    if (emailError != null || passwordError != null) {
      setState(() => _message = 'Lütfen alanlardaki hataları düzeltin.');
      return;
    }

    setState(() => _isLoading = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('remember_me', rememberMe);
      if (rememberMe) {
        await prefs.setString('remember_email', emailText);
      } else {
        await prefs.remove('remember_email');
      }
      final response = await authRepo.signIn(
        email: emailText,
        password: passwordText,
      );
      if (response.session == null) {
        setState(
          () =>
              _message = 'Giriş yapılamadı. Lütfen bilgilerinizi kontrol edin.',
        );
        return;
      }
      final sanction=await activeBlockingSanction();
      if(sanction!=null){if(mounted)context.go('/sanction',extra:sanction);return;}
      try {
        final profileData = await profileRepo.getCurrentProfile();
        final onboardingCompleted =
            profileData?['onboarding_completed'] == true;
        if (mounted) {
          context.go(onboardingCompleted ? '/home' : '/onboarding');
        }
      } catch (_) {
        if (mounted) {
          context.go('/onboarding');
        }
      }
    } catch (error) {
      setState(() => _message = AuthErrorMapper.map(error));
    } finally {
      setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    // Giriş ekranının arka planı her temada koyudur.
    return AnnotatedRegion<SystemUiOverlayStyle>(value: systemBars(Brightness.dark), child: Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[Color(0xFF070B14),Color(0xFF10213B),Color(0xFF0A171D),Color(0xFF070B14)],stops:[0,.38,.72,1])),
        child: SafeArea(child: Center(child: ConstrainedBox(constraints:const BoxConstraints(maxWidth:680),child:Container(
          margin: const EdgeInsets.all(18),
          decoration: BoxDecoration(color:Theme.of(c).colorScheme.surface.withValues(alpha:.82),borderRadius:BorderRadius.circular(32),border:Border.all(color:Theme.of(c).colorScheme.outlineVariant.withValues(alpha:.45)),boxShadow:[BoxShadow(color:Theme.of(c).colorScheme.shadow.withValues(alpha:.12),blurRadius:40,offset:const Offset(0,18))]),
          clipBehavior: Clip.antiAlias,
          child:ListView(
          padding: const EdgeInsets.all(28),
          children: [
            const SizedBox(height: 18),
            Center(child:Container(padding:const EdgeInsets.symmetric(horizontal:12,vertical:7),decoration:BoxDecoration(color:Theme.of(c).colorScheme.primaryContainer.withValues(alpha:.55),borderRadius:BorderRadius.circular(99),border:Border.all(color:Theme.of(c).colorScheme.primary.withValues(alpha:.25))),child:const Text('⚾  SPOR • TOPLULUK • CANLI',style:TextStyle(fontSize:11,fontWeight:FontWeight.w900,letterSpacing:1.1)))),
            const SizedBox(height: 20),
            Container(width:82,height:82,decoration:BoxDecoration(shape:BoxShape.circle,gradient:const LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[Color(0xFF4F8CFF),Color(0xFF35D6C7)]),boxShadow:[BoxShadow(color:Theme.of(c).colorScheme.primary.withValues(alpha:.35),blurRadius:32)]),child:const Icon(Icons.sports_baseball,size:44,color:Colors.white)),
            const SizedBox(height: 18),
            const Text(
              'BASEBALL',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.w900,
                letterSpacing: 3,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              register ? 'Spor dünyasına katıl' : 'Sahaya tekrar hoş geldin',
              textAlign: TextAlign.center,
              style: Theme.of(c).textTheme.titleMedium,
            ),
            const SizedBox(height: 34),
            if (register) ...[
              Center(child: Column(children:[
                Container(width:96,height:96,decoration:BoxDecoration(shape:BoxShape.circle,border:Border.all(color:Theme.of(context).colorScheme.primary,width:3),boxShadow:[BoxShadow(color:Theme.of(context).colorScheme.primary.withValues(alpha:.25),blurRadius:24)]),clipBehavior:Clip.antiAlias,child:avatarFile!=null?Image.memory(avatarFile!.bytes,fit:BoxFit.cover,filterQuality:FilterQuality.high):const Icon(Icons.person_add_alt_1,size:38)),
                TextButton.icon(onPressed:()async{final x=await ProfileImageEditor.pickAndCrop(context,cover:false);if(x!=null&&mounted)setState(()=>avatarFile=x);},icon:const Icon(Icons.add_a_photo_outlined),label:Text(avatarFile==null?'Profil fotoğrafı ekle':'Fotoğrafı değiştir'))
              ])),
              TextButton.icon(onPressed:()async{final x=await ProfileImageEditor.pickAndCrop(context,cover:true);if(x!=null&&mounted)setState(()=>coverFile=x);},icon:Icon(coverFile==null?Icons.landscape_outlined:Icons.check_circle_outline),label:Text(coverFile==null?'Banner ekle (isteğe bağlı)':'Bannerı değiştir • hazır ✓')),
              if(coverFile!=null)...[
                const SizedBox(height:8),
                ClipRRect(borderRadius:BorderRadius.circular(18),child:AspectRatio(aspectRatio:8/3,child:Image.memory(coverFile!.bytes,fit:BoxFit.cover,filterQuality:FilterQuality.high))),
              ],
              const SizedBox(height:12),
              UsernameField(
                controller: username,
                errorText: _usernameError,
                isChecking: _checkingUsername,
                available: _usernameAvailable,
                statusText: _usernameStatus,
                statusColor: _usernameAvailable
                    ? Colors.green
                    : Colors.redAccent,
                onChanged: _updateUsernameError,
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: displayName,
                textInputAction: TextInputAction.next,
                onChanged: _updateDisplayNameError,
                decoration: InputDecoration(
                  labelText: 'Görünen ad',
                  prefixIcon: const Icon(Icons.badge_outlined),
                  errorText: _displayNameError,
                ),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: email,
              keyboardType: register ? TextInputType.emailAddress : TextInputType.text,
              textInputAction: TextInputAction.next,
              onChanged: _updateEmailError,
              decoration: InputDecoration(
                labelText: register ? 'E-posta' : 'E-posta veya kullanıcı adı',
                hintText: register ? 'ornek@mail.com' : 'ornek@mail.com veya @kullaniciadi',
                prefixIcon: const Icon(Icons.alternate_email),
                errorText: _emailError,
              ),
            ),
            const SizedBox(height: 12),
            BaseballPasswordField(
              controller: password,
              label: 'Şifre',
              helperText: register
                  ? 'En az 8 karakter, büyük harf, küçük harf, rakam ve özel karakter.'
                  : null,
              textInputAction: register
                  ? TextInputAction.next
                  : TextInputAction.done,
              onChanged: _updatePasswordError,
              errorText: _passwordError,
            ),
            if (register) ...[
              const SizedBox(height: 12),
              PasswordStrengthIndicator(
                strength: AuthValidators.passwordStrength(password.text),
              ),
              const SizedBox(height: 12),
              BaseballPasswordField(
                controller: confirmPassword,
                label: 'Şifre tekrar',
                textInputAction: TextInputAction.done,
                onChanged: _updateConfirmPasswordError,
                errorText: _confirmPasswordError,
              ),
            ],
            if (!register) CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: rememberMe,
              onChanged: (v)=>setState(()=>rememberMe=v??true),
              title: const Text('Beni hatırla'),
              subtitle: const Text('Giriş bilgisini bu cihazda hatırla'),
              controlAffinity: ListTileControlAffinity.leading,
            ),
            const SizedBox(height: 8),
            AuthErrorMessage(message: _message),
            SizedBox(
              height: 54,
              child: FilledButton(
                onPressed: _isLoading ? null : _submit,
                child: _isLoading
                    ? const CircularProgressIndicator(color: Colors.white)
                    : Text(
                        register ? 'Hesap Oluştur' : 'Giriş Yap',
                        style: const TextStyle(fontWeight: FontWeight.w900),
                      ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                const Expanded(child: Divider()),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(
                    'veya',
                    style: Theme.of(c).textTheme.bodySmall,
                  ),
                ),
                const Expanded(child: Divider()),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 52,
              child: OutlinedButton.icon(
                onPressed: _isLoading ? null : _signInWithGoogle,
                icon: Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    'G',
                    style: TextStyle(
                      color: Color(0xFF4285F4),
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                label: const Text(
                  'Google ile devam et',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
            if (!register) ...[
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => c.push('/forgot-password'),
                child: const Text('Şifremi unuttum'),
              ),
              if (!register)
                TextButton.icon(
                  onPressed: () => c.push('/support'),
                  icon: const Icon(Icons.support_agent_outlined),
                  label: const Text('Girişte sorun mu var? Destek'),
                ),
            ],
            const SizedBox(height: 18),
            TextButton(
              onPressed: () => setState(() {
                register = !register;
                _message = null;
                _emailError = null;
                _passwordError = null;
                _confirmPasswordError = null;
                _usernameError = null;
                _displayNameError = null;
                _usernameStatus = null;
              }),
              child: Text(
                register
                    ? 'Zaten hesabın var mı? Giriş yap'
                    : 'Hesabın yok mu? Kayıt ol',
              ),
            ),
            const SizedBox(height: 24),
            const Text(
              'Tek hesap. Canlı skorlar, topluluklar, hikayeler ve daha fazlası.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey, fontSize: 12),
            ),
          ],
        )))),
      ),
    )));
  }
}
