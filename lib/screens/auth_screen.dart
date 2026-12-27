import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/branding/baseball_wordmark.dart';
import '../core/design/bb.dart';
import '../core/media/profile_image_editor.dart';
import '../core/system_bars.dart';
import '../features/auth/data/auth_repository.dart';
import '../features/auth/helpers/auth_error_mapper.dart';
import '../features/auth/helpers/auth_validators.dart';
import '../features/auth/presentation/code_field.dart';
import '../features/moderation/sanction_screen.dart';
import '../features/profile/data/profile_repository.dart';

/// Google girişi sunucuda açıksa düğmesi görünür.
final googleSignInEnabledProvider = FutureProvider<bool>((ref) async {
  final rest = Uri.parse(Supabase.instance.client.rest.url);
  final r = await http.get(rest.replace(path: '/auth/v1/settings'), headers: Supabase.instance.client.rest.headers);
  final external = (jsonDecode(r.body) as Map)['external'];
  return external is Map && external['google'] == true;
});

/// Girişten sonra gidilecek ekran: yaptırım, ilk kurulum ya da ana sayfa.
Future<void> enterApp(BuildContext context, ProfileRepository profiles) async {
  final sanction = await activeBlockingSanction();
  if (!context.mounted) return;
  if (sanction != null) {
    context.go('/sanction', extra: sanction);
    return;
  }
  final client = Supabase.instance.client;
  // İki adımlı girişi açık hesap, kodu yazmadan hiçbir veriyi okuyamaz.
  if (await client.rpc('mfa_ok') == false) {
    if (context.mounted) context.go('/mfa');
    return;
  }
  final profile = await profiles.getCurrentProfile();
  if (profile?['frozen_at'] != null) {
    await client.from('profiles').update({'frozen_at': null}).eq('id', client.auth.currentUser!.id);
    if (context.mounted) showMessage(context, 'Tekrar hoş geldin. Hesabın yeniden açıldı.');
  }
  if (context.mounted) context.go(profile?['onboarding_completed'] == true ? '/home' : '/onboarding');
}

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key, this.register = false});
  final bool register;
  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  late bool _register = widget.register;
  bool _busy = false, _hidden = true, _info = false, _returning = false;
  String? _message, _emailError, _passwordError, _usernameError, _nameError;
  bool? _free;
  bool _checking = false;
  ProfileImageSelection? _photo;
  Timer? _debounce;
  StreamSubscription<AuthState>? _authSub;
  bool _waitingGoogle = false;

  /// Dolu ise bu adrese gelen onay kodu bekleniyor.
  String? _confirming;
  bool _fresh = false;
  final _code = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _username = TextEditingController();
  final _name = TextEditingController();

  @override
  void initState() {
    super.initState();
    _authSub = Supabase.instance.client.auth.onAuthStateChange.listen((e) {
      if (_waitingGoogle && e.session != null && mounted) {
        _waitingGoogle = false;
        unawaited(_enter());
      }
    });
    SharedPreferences.getInstance().then((p) {
      final known = p.getString('remember_email') ?? '';
      if (!mounted || known.isEmpty) return;
      setState(() => _returning = true);
      if (_email.text.isEmpty && !_register) _email.text = known;
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _authSub?.cancel();
    for (final c in [_code, _email, _password, _username, _name]) {
      c.dispose();
    }
    super.dispose();
  }

  void _set(VoidCallback f) {
    if (mounted) setState(f);
  }

  void _say(String? text, {bool info = false}) => _set(() {
        _message = text;
        _info = info;
      });

  Future<void> _enter() async {
    try {
      await enterApp(context, ref.read(profileRepositoryProvider));
    } catch (e) {
      _say(AuthErrorMapper.map(e));
    }
  }

  void _usernameChanged(String value) {
    _debounce?.cancel();
    setState(() {
      _usernameError = value.isEmpty ? null : AuthValidators.validateUsername(AuthValidators.normalizeUsername(value));
      _free = null;
      _checking = _usernameError == null && value.isNotEmpty;
    });
    if (!_checking) return;
    _debounce = Timer(const Duration(milliseconds: 450), () async {
      bool? free;
      String? error;
      try {
        free = await ref.read(profileRepositoryProvider).isUsernameAvailable(value);
      } catch (_) {
        error = 'Kullanıcı adı kontrol edilemedi. İnternetini kontrol et.';
      }
      if (_username.text != value) return;
      _set(() {
        _checking = false;
        _free = free;
        _usernameError = error ?? (free == false ? 'Bu kullanıcı adı alınmış.' : null);
      });
    });
  }

  Future<void> _google() async {
    _say(null);
    _waitingGoogle = true;
    try {
      if (!await ref.read(authRepositoryProvider).signInWithGoogle()) _say('Google giriş ekranı açılamadı.');
    } catch (e) {
      _waitingGoogle = false;
      _say(AuthErrorMapper.map(e));
    }
  }

  Future<void> _submit() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    final email = _email.text.trim();
    final password = _password.text;
    setState(() {
      _message = null;
      _emailError = _register || (email.contains('@') && !email.startsWith('@'))
          ? AuthValidators.validateEmail(email)
          : (email.length < 3 ? 'E-postanı ya da kullanıcı adını yaz.' : null);
      _passwordError = _register ? AuthValidators.validatePassword(password) : (password.isEmpty ? 'Şifreni yaz.' : null);
      if (_register) {
        _nameError = AuthValidators.validateDisplayName(_name.text);
        _usernameError ??= AuthValidators.validateUsername(AuthValidators.normalizeUsername(_username.text));
      }
    });
    if (_emailError != null || _passwordError != null) return;
    if (_register && (_nameError != null || _usernameError != null)) return;
    if (_register && _free != true) return _say('Kullanıcı adının kontrol edilmesini bekle.');

    setState(() => _busy = true);
    try {
      if (_register) {
        await _createAccount(email, password);
      } else {
        final r = await ref.read(authRepositoryProvider).signIn(email: email, password: password);
        if (r.session == null) return _say('Giriş yapılamadı. Bilgilerini kontrol et.');
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('remember_email', email);
        TextInput.finishAutofillContext();
        if (mounted) await _enter();
      }
    } catch (e) {
      if ('$e'.toLowerCase().contains('email not confirmed') && email.contains('@')) {
        await _askCode(email, fresh: false);
      } else {
        _say(AuthErrorMapper.map(e));
      }
    } finally {
      _set(() => _busy = false);
    }
  }

  Future<void> _createAccount(String email, String password) async {
    final auth = ref.read(authRepositoryProvider);
    final r = await auth.signUp(email: email, password: password, username: _username.text, displayName: _name.text.trim());
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('remember_email', email);
    if (r.session == null && auth.currentSession == null) {
      // Kayıtlı adrese sunucu yeni hesap açmaz, kimlik listesi boş döner.
      if (r.user?.identities?.isEmpty ?? false) return _say('Bu e-posta zaten kayıtlı. Giriş yapabilir ya da şifreni yenileyebilirsin.');
      return _askCode(email, fresh: true);
    }
    await _finishAccount();
  }

  /// Onay kodu adımı. Giriş denemesinden gelindiyse yeni kod istenir.
  Future<void> _askCode(String email, {required bool fresh}) async {
    _set(() {
      _confirming = email;
      _fresh = fresh;
      _message = null;
      _code.clear();
    });
    if (!fresh) await _resend();
  }

  Future<void> _resend() async {
    _say(null);
    try {
      await ref.read(authRepositoryProvider).resendSignUp(_confirming!);
    } catch (e) {
      _say(AuthErrorMapper.map(e));
    }
  }

  Future<void> _confirm() async {
    if (_busy) return;
    if (_code.text.length < 6) return _say('Kodun tamamını yaz.');
    setState(() => _busy = true);
    try {
      await ref.read(authRepositoryProvider).confirmSignUp(_confirming!, _code.text);
      _fresh ? await _finishAccount() : await _enter();
    } catch (e) {
      _say(AuthErrorMapper.map(e));
    } finally {
      _set(() => _busy = false);
    }
  }

  Future<void> _finishAccount() async {
    final profiles = ref.read(profileRepositoryProvider);
    String? url;
    if (_photo != null) {
      try {
        url = await profiles.uploadProfileImage(bytes: _photo!.bytes, extension: _photo!.extension, cover: false);
      } catch (_) {
        if (mounted) showMessage(context, 'Fotoğraf yüklenemedi. Profilinden yeniden ekleyebilirsin.');
      }
    }
    await profiles.updateProfile(
      displayName: _name.text.trim(),
      username: _username.text,
      bio: '',
      avatarUrl: url,
      onboardingCompleted: false,
    );
    if (mounted) context.go('/onboarding');
  }

  void _switch() => setState(() {
        _register = !_register;
        _message = _emailError = _passwordError = _usernameError = _nameError = null;
        _password.clear();
        if (_register && !_email.text.contains('@')) _email.clear();
      });

  Widget _field(
    String label,
    TextEditingController controller, {
    String? error,
    String? helper,
    TextInputType? type,
    List<String>? autofill,
    ValueChanged<String>? onChanged,
    TextInputAction action = TextInputAction.next,
    bool secret = false,
    Widget? suffix,
    TextCapitalization caps = TextCapitalization.none,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextField(
          controller: controller,
          enabled: !_busy,
          obscureText: secret && _hidden,
          keyboardType: type,
          autofillHints: autofill,
          autocorrect: false,
          enableSuggestions: !secret,
          textCapitalization: caps,
          textInputAction: action,
          onChanged: onChanged,
          onSubmitted: action == TextInputAction.done ? (_) => _submit() : null,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500),
          decoration: InputDecoration(
            labelText: label,
            errorText: error,
            helperText: helper,
            suffixIcon: secret
                ? IconButton(
                    tooltip: _hidden ? 'Şifreyi göster' : 'Şifreyi gizle',
                    onPressed: () => setState(() => _hidden = !_hidden),
                    icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                  )
                : suffix,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final google = ref.watch(googleSignInEnabledProvider).valueOrNull ?? false;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: systemBars(Brightness.light),
      child: Scaffold(
        body: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: IntrinsicHeight(
                child: Column(children: [
                  _BallHeader(small: _register || _confirming != null),
                  Expanded(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 480),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
                          child: _confirming != null ? _codeStep(c) : AutofillGroup(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                              Text(_register ? 'Aramıza katıl' : _returning ? 'Tekrar hoş geldin' : 'Hoş geldin', style: display(31, color: c.onSurface)),
                              const SizedBox(height: 18),
                              if (_register) ...[
                                Row(children: [
                                  GestureDetector(onTap: _busy ? null : _pickPhoto, child: _photoCircle(c)),
                                  const SizedBox(width: 8),
                                  TextButton(onPressed: _busy ? null : _pickPhoto, child: Text(_photo == null ? 'Fotoğraf ekle' : 'Fotoğrafı değiştir')),
                                ]),
                                const SizedBox(height: 14),
                                _field('Adın', _name, error: _nameError, autofill: const [AutofillHints.name], caps: TextCapitalization.words),
                                _field(
                                  'Kullanıcı adı',
                                  _username,
                                  error: _usernameError,
                                  autofill: const [AutofillHints.newUsername],
                                  onChanged: _usernameChanged,
                                  suffix: _checking
                                      ? const Padding(padding: EdgeInsets.all(14), child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)))
                                      : _free == true
                                          ? const Icon(Icons.check_circle_rounded, color: Color(0xFF2B7A4B), semanticLabel: 'Uygun')
                                          : null,
                                ),
                              ],
                              _field(
                                _register ? 'E-posta' : 'E-posta veya kullanıcı adı',
                                _email,
                                error: _emailError,
                                helper: _register ? 'Bu adrese doğrulama kodu göndereceğiz.' : null,
                                type: TextInputType.emailAddress,
                                autofill: _register ? const [AutofillHints.email] : const [AutofillHints.username, AutofillHints.email],
                              ),
                              _field(
                                'Şifre',
                                _password,
                                error: _passwordError,
                                helper: _register ? 'En az 8 karakter; büyük ve küçük harf, rakam ve işaret.' : null,
                                secret: true,
                                autofill: [_register ? AutofillHints.newPassword : AutofillHints.password],
                                action: TextInputAction.done,
                              ),
                              if (_message != null) _note(c),
                              if (!_register)
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton(onPressed: () => context.push('/forgot-password'), child: const Text('Şifreni mi unuttun?')),
                                ),
                              const SizedBox(height: 4),
                              SizedBox(
                                height: 54,
                                child: FilledButton(
                                  onPressed: _busy ? null : _submit,
                                  child: _busy
                                      ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.4))
                                      : Text(_register ? 'Devam et' : 'Giriş yap'),
                                ),
                              ),
                              if (google) ...[
                                const SizedBox(height: 12),
                                SizedBox(height: 52, child: OutlinedButton(onPressed: _busy ? null : _google, child: const Text('Google ile devam et'))),
                              ],
                              const SizedBox(height: 12),
                              SizedBox(height: 54, child: OutlinedButton(onPressed: _busy ? null : _switch, child: Text(_register ? 'Zaten hesabım var' : 'Hesap oluştur'))),
                              const Spacer(),
                              const SizedBox(height: 10),
                              Center(child: TextButton(onPressed: _busy ? null : () => showGuestSupport(context, contact: _email.text.trim()), child: const Text('Yardım al'))),
                            ]),
                          ),
                        ),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _note(ColorScheme c) => Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: _info ? c.primaryContainer : c.errorContainer, borderRadius: BorderRadius.circular(14)),
        child: Text(_message!, style: TextStyle(fontWeight: FontWeight.w600, color: _info ? c.onPrimaryContainer : c.onErrorContainer)),
      );

  Widget _codeStep(ColorScheme c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Hesabını doğrula', style: display(31, color: c.onSurface)),
        const SizedBox(height: 6),
        Text('$_confirming adresine doğrulama kodu gönderdik. Hesabın kodu yazınca açılır. Gelen kutunda yoksa istenmeyen klasörüne bak.', style: const TextStyle(fontSize: 17)),
        const SizedBox(height: 20),
        CodeField(controller: _code, enabled: !_busy, onResend: _resend, onSubmitted: _confirm),
        const SizedBox(height: 8),
        if (_message != null) _note(c),
        SizedBox(
          height: 54,
          child: FilledButton(onPressed: _busy ? null : _confirm, child: _busy ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.4)) : const Text('Doğrula')),
        ),
        const SizedBox(height: 12),
        SizedBox(height: 54, child: OutlinedButton(onPressed: _busy ? null : () => setState(() => (_confirming = null, _message = null)), child: const Text('Geri dön'))),
        const Spacer(),
        const SizedBox(height: 10),
        Center(child: TextButton(onPressed: () => showGuestSupport(context, contact: _confirming!), child: const Text('Yardım al'))),
      ]);

  Widget _photoCircle(ColorScheme c) => ClipOval(
        child: _photo == null
            ? Container(width: 68, height: 68, color: c.surfaceContainerHigh, child: Icon(Icons.add_a_photo_outlined, color: c.primary, semanticLabel: 'Profil fotoğrafı ekle'))
            : Image.memory(_photo!.bytes, width: 68, height: 68, fit: BoxFit.cover),
      );

  Future<void> _pickPhoto() async {
    final x = await ProfileImageEditor.pickAndCrop(context, cover: false);
    if (x != null) _set(() => _photo = x);
  }
}

/// Hesabına giremeyen kişinin destek mesajı; uygulama sahibine düşer.
Future<void> showGuestSupport(BuildContext context, {String contact = ''}) async {
  final sent = await showModalBottomSheet<bool>(context: context, isScrollControlled: true, builder: (_) => _GuestSupport(contact: contact));
  if (sent == true && context.mounted) showMessage(context, 'Mesajın ulaştı. Yazdığın adrese dönüş yapacağız.');
}

class _GuestSupport extends StatefulWidget {
  const _GuestSupport({required this.contact});
  final String contact;
  @override
  State<_GuestSupport> createState() => _GuestSupportState();
}

class _GuestSupportState extends State<_GuestSupport> {
  late final _contact = TextEditingController(text: widget.contact.contains('@') ? widget.contact : '');
  final _body = TextEditingController();
  bool _busy = false;
  String? _contactError, _bodyError;

  @override
  void dispose() {
    _contact.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _contactError = AuthValidators.validateEmail(_contact.text.trim());
      _bodyError = _body.text.trim().length < 5 ? 'Ne olduğunu kısaca yaz.' : null;
    });
    if (_busy || _contactError != null || _bodyError != null) return;
    setState(() => _busy = true);
    try {
      await Supabase.instance.client.rpc('guest_support', params: {'p_contact': _contact.text.trim(), 'p_body': _body.text.trim()});
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _bodyError = '$e'.contains('cok_fazla_istek') ? 'Kısa sürede çok mesaj gönderildi. Bir saat sonra yeniden dene.' : 'Gönderilemedi. İnternetini kontrol edip tekrar dene.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Yardım al', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 4),
            const Text('Giriş yapamıyor ya da hesap açamıyorsan bize yaz. Şifreni yazma.', style: TextStyle(fontSize: 16)),
            const SizedBox(height: 16),
            TextField(controller: _contact, keyboardType: TextInputType.emailAddress, autofillHints: const [AutofillHints.email], decoration: InputDecoration(labelText: 'Sana ulaşacağımız e-posta', errorText: _contactError)),
            const SizedBox(height: 14),
            TextField(controller: _body, minLines: 4, maxLines: 7, maxLength: 1000, textCapitalization: TextCapitalization.sentences, decoration: InputDecoration(labelText: 'Ne oldu?', alignLabelWithHint: true, errorText: _bodyError, errorMaxLines: 2)),
            const SizedBox(height: 8),
            SizedBox(height: 54, child: FilledButton(onPressed: _busy ? null : _send, child: Text(_busy ? 'Gönderiliyor' : 'Gönder'))),
          ]),
        ),
      );
}

/// Krem deri, kırmızı dikiş ve logo: beyzbol topu.
class _BallHeader extends StatelessWidget {
  const _BallHeader({this.small = false});
  final bool small;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
      height: (small ? 118 : 250) + top,
      width: double.infinity,
      color: Palet.cream,
      child: ClipRect(
        child: CustomPaint(
          painter: const StitchPainter(),
          child: Padding(
            padding: EdgeInsets.only(top: top),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              BaseballWordmark(height: small ? 62 : 96),
              if (!small) ...[
                const SizedBox(height: 12),
                const Text('Sporseverlerin buluştuğu yer', textScaler: TextScaler.noScaling, style: TextStyle(color: Palet.navy, fontSize: 16, fontWeight: FontWeight.w600)),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}
