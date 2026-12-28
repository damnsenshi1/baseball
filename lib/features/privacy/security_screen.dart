import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/design/bb.dart';
import '../../screens/auth_screen.dart' show enterApp;
import '../auth/data/account_switcher.dart';
import '../auth/data/auth_repository.dart';
import '../auth/helpers/auth_error_mapper.dart';
import '../auth/helpers/auth_validators.dart';
import '../live_scores/match_data.dart' show months;
import '../profile/data/profile_repository.dart';

GoTrueClient get _auth => Supabase.instance.client.auth;

/// `mfa.listFactors()` her çağrıda oturumu yeniler; ekran onu dinlediği için sonsuz
/// döngüye girip sunucuyu kilitliyordu. Kişi bilgisi oturuma dokunmadan okunur.
Future<List<Factor>> _allFactors() async => [for (final f in (await _auth.getUser()).user?.factors ?? const <Factor>[]) if (f.factorType == FactorType.totp) f];
Future<List<Factor>> _activeFactors() async => [for (final f in await _allFactors()) if (f.status == FactorStatus.verified) f];

final _factorsProvider = FutureProvider.autoDispose<List<Factor>>((ref) {
  ref.watch(authScopeProvider);
  return _activeFactors();
});
final _sessionsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  ref.watch(authScopeProvider);
  return List<Map<String, dynamic>>.from(await Supabase.instance.client.rpc('my_sessions') as List);
});

/// İki adımlı giriş ve açık oturumlar.
class SecurityScreen extends ConsumerWidget {
  const SecurityScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final factors = ref.watch(_factorsProvider), sessions = ref.watch(_sessionsProvider);
    final on = factors.valueOrNull?.isNotEmpty == true;

    Future<void> mfa() async {
      if (!on) {
        await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const _EnrollScreen()));
      } else {
        if (!await askConfirm(context, title: 'İki adımlı giriş kapatılsın mı?', text: 'Hesabına girmek için yalnızca şifren yeterli olur.', yes: 'Kapat', danger: true)) return;
        try {
          for (final f in factors.value!) {
            await _auth.mfa.unenroll(f.id);
          }
          await _auth.refreshSession();
          if (context.mounted) showMessage(context, 'İki adımlı giriş kapatıldı.');
        } catch (_) {
          if (context.mounted) showMessage(context, 'Kapatılamadı. Bağlantını kontrol edip tekrar dene.');
        }
      }
      ref.invalidate(_factorsProvider);
      ref.invalidate(_sessionsProvider);
    }

    Future<void> end(Map<String, dynamic> s) async {
      if (!await askConfirm(context, title: 'Bu oturum kapatılsın mı?', text: 'O cihazda yeniden giriş yapmak gerekir.', yes: 'Oturumu kapat', danger: true)) return;
      try {
        await Supabase.instance.client.rpc('end_session', params: {'p_id': s['id']});
        ref.invalidate(_sessionsProvider);
      } catch (_) {
        if (context.mounted) showMessage(context, 'Oturum kapatılamadı. Tekrar dene.');
      }
    }

    final list = sessions.valueOrNull ?? const <Map<String, dynamic>>[];
    return Scaffold(
      appBar: const PageHeader(title: 'Güvenlik'),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(_factorsProvider);
          ref.invalidate(_sessionsProvider);
        },
        child: ListView(padding: const EdgeInsets.only(bottom: 28), children: [
          SwitchListTile(
            title: const Text('İki adımlı giriş'),
            subtitle: const Text('Girişte şifrenden sonra doğrulama uygulamandaki kod da sorulur.'),
            value: on,
            onChanged: factors.hasValue ? (_) => mfa() : null,
          ),
          if (factors.hasError) EmptyNote(text: 'Güvenlik ayarların yüklenemedi.', action: 'Tekrar dene', onAction: () => ref.invalidate(_factorsProvider)),
          const Divider(indent: 16, endIndent: 16),
          SettingRow('Şifreyi değiştir', note: 'E-postana bir kod göndeririz.', onTap: () => context.push('/forgot-password', extra: _auth.currentUser?.email ?? '')),
          SettingRow('E-postayı değiştir', note: _auth.currentUser?.email ?? '', onTap: () => context.push('/settings/email')),
          const SectionTitle('Açık oturumlar'),
          if (sessions.isLoading && list.isEmpty) const Padding(padding: EdgeInsets.all(28), child: Center(child: CircularProgressIndicator())),
          if (sessions.hasError) EmptyNote(text: 'Oturumlar yüklenemedi.', action: 'Tekrar dene', onAction: () => ref.invalidate(_sessionsProvider)),
          for (final s in list)
            ListTile(
              leading: Icon(s['is_current'] == true ? Icons.smartphone_rounded : Icons.devices_other_rounded),
              title: Text(s['is_current'] == true ? 'Bu telefon' : _device('${s['agent'] ?? ''}')),
              subtitle: Text(s['is_current'] == true ? 'Şu an açık' : _seen('${s['last_seen'] ?? s['created_at'] ?? ''}')),
              trailing: s['is_current'] == true ? null : TextButton(onPressed: () => end(s), child: const Text('Kapat')),
            ),
          if (list.length > 1)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: OutlinedButton(
                onPressed: () async {
                  if (!await askConfirm(context, title: 'Diğer bütün oturumlar kapatılsın mı?', yes: 'Hepsini kapat', danger: true)) return;
                  try {
                    await _auth.signOut(scope: SignOutScope.others);
                    ref.invalidate(_sessionsProvider);
                    if (context.mounted) showMessage(context, 'Diğer oturumlar kapatıldı.');
                  } catch (_) {
                    if (context.mounted) showMessage(context, 'Oturumlar kapatılamadı. Tekrar dene.');
                  }
                },
                child: const Text('Diğer oturumları kapat'),
              ),
            ),
        ]),
      ),
    );
  }

  static String _device(String agent) => agent.contains('Mozilla') ? 'Tarayıcı' : 'BASEBALL uygulaması';
  static String _seen(String v) {
    final d = DateTime.tryParse(v)?.toLocal();
    return d == null ? '' : 'Son kullanım: ${d.day} ${months[d.month - 1]}, ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }
}

/// Doğrulama uygulamasını hesaba bağlar.
class _EnrollScreen extends StatefulWidget {
  const _EnrollScreen();
  @override
  State<_EnrollScreen> createState() => _EnrollScreenState();
}

class _EnrollScreenState extends State<_EnrollScreen> {
  final _code = TextEditingController();
  AuthMFAEnrollResponse? _factor;
  bool _busy = false, _failed = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    setState(() => _failed = false);
    try {
      // Yarım kalmış eski denemeler temizlenir.
      for (final f in await _allFactors()) {
        if (f.status == FactorStatus.unverified) await _auth.mfa.unenroll(f.id);
      }
      final r = await _auth.mfa.enroll(factorType: FactorType.totp, issuer: 'BASEBALL', friendlyName: 'Telefon');
      if (mounted) setState(() => _factor = r);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _save() async {
    if (_busy || _code.text.length != 6) return setState(() => _error = _code.text.length == 6 ? null : 'Uygulamadaki 6 haneli kodu yaz.');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _auth.mfa.challengeAndVerify(factorId: _factor!.id, code: _code.text);
      if (!mounted) return;
      Navigator.pop(context);
      showMessage(context, 'İki adımlı giriş açıldı.');
    } catch (_) {
      if (mounted) setState(() => _error = 'Kod doğru değil. Yenisini yazıp tekrar dene.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final totp = _factor?.totp;
    return Scaffold(
      appBar: const PageHeader(title: 'İki adımlı giriş'),
      body: _failed
          ? EmptyNote(text: 'Kurulum başlatılamadı.', action: 'Tekrar dene', onAction: _start)
          : totp == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(padding: const EdgeInsets.fromLTRB(24, 8, 24, 24), children: [
                  const Text('Google Authenticator gibi bir doğrulama uygulaması kur, sonra hesabını ona ekle.', style: TextStyle(fontSize: 17)),
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: () async {
                      if (!await launchUrl(Uri.parse(totp.uri), mode: LaunchMode.externalApplication).catchError((_) => false) && context.mounted) {
                        showMessage(context, 'Doğrulama uygulaması bulunamadı. Kurulum anahtarını elle ekleyebilirsin.');
                      }
                    },
                    child: const Text('Doğrulama uygulamasında aç'),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: totp.secret));
                      if (context.mounted) showMessage(context, 'Kurulum anahtarı kopyalandı.');
                    },
                    child: const Text('Kurulum anahtarını kopyala'),
                  ),
                  const SizedBox(height: 18),
                  Center(child: Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)), child: QrImageView(data: totp.uri, size: 170, semanticsLabel: 'Kurulum kare kodu'))),
                  const SizedBox(height: 6),
                  Text('Uygulama başka bir telefondaysa bu kodu okut.', textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 22),
                  _SixDigits(controller: _code, label: 'Uygulamadaki kod', error: _error, onDone: _save),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: _busy ? null : _save, child: const Text('Aç')),
                  const SizedBox(height: 14),
                  Text('Kurulum anahtarını güvenli bir yere yaz. Telefonunu kaybedersen hesabına onunla girersin.', style: Theme.of(context).textTheme.bodyMedium),
                ]),
    );
  }
}

class _SixDigits extends StatelessWidget {
  const _SixDigits({required this.controller, required this.label, required this.onDone, this.error, this.autofocus = false});
  final TextEditingController controller;
  final String label;
  final String? error;
  final bool autofocus;
  final VoidCallback onDone;
  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        autofocus: autofocus,
        keyboardType: TextInputType.number,
        autofillHints: const [AutofillHints.oneTimeCode],
        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
        textAlign: TextAlign.center,
        onChanged: (v) => v.length == 6 ? onDone() : null,
        style: display(34, color: Theme.of(context).colorScheme.onSurface).copyWith(letterSpacing: 8),
        decoration: InputDecoration(labelText: label, errorText: error, errorMaxLines: 3),
      );
}

/// Girişin ikinci adımı.
class MfaScreen extends ConsumerStatefulWidget {
  const MfaScreen({super.key});
  @override
  ConsumerState<MfaScreen> createState() => _MfaScreenState();
}

class _MfaScreenState extends ConsumerState<MfaScreen> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    if (_busy || _code.text.length != 6) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final f = (await _activeFactors()).firstOrNull;
      if (f == null) throw const AuthException('factor');
      await _auth.mfa.challengeAndVerify(factorId: f.id, code: _code.text);
      await AccountSwitcher.rememberCurrent();
      if (mounted) await enterApp(context, ref.read(profileRepositoryProvider));
    } on AuthException {
      _code.clear();
      if (mounted) setState(() => _error = 'Kod doğru değil. Uygulamadaki yeni kodu yaz.');
    } catch (_) {
      if (mounted) setState(() => _error = 'Bağlantı kurulamadı. Tekrar dene.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: ListView(padding: const EdgeInsets.fromLTRB(24, 48, 24, 24), children: [
            Text('Girişini doğrula', style: Theme.of(context).textTheme.headlineLarge),
            const SizedBox(height: 8),
            const Text('Doğrulama uygulamanda BASEBALL için görünen 6 haneli kodu yaz.', style: TextStyle(fontSize: 17)),
            const SizedBox(height: 26),
            _SixDigits(controller: _code, label: 'Doğrulama kodu', error: _error, onDone: _verify, autofocus: true),
            const SizedBox(height: 20),
            FilledButton(onPressed: _busy ? null : _verify, child: Text(_busy ? 'Kontrol ediliyor' : 'Devam et')),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () async {
                try {
                  await ref.read(authRepositoryProvider).signOut();
                } catch (_) {}
                if (context.mounted) context.go('/auth');
              },
              child: const Text('Başka hesapla gir'),
            ),
          ]),
        ),
      );
}

/// E-posta değiştirme. Kod hem eski hem yeni adrese gider.
class EmailChangeScreen extends StatefulWidget {
  const EmailChangeScreen({super.key});
  @override
  State<EmailChangeScreen> createState() => _EmailChangeScreenState();
}

class _EmailChangeScreenState extends State<EmailChangeScreen> {
  final _email = TextEditingController(), _new = TextEditingController(), _old = TextEditingController();
  final _current = _auth.currentUser?.email ?? '';
  bool _busy = false, _sent = false, _newDone = false, _oldDone = false;
  String? _emailError, _newError, _oldError;

  @override
  void dispose() {
    for (final c in [_email, _new, _old]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _send() async {
    final email = _email.text.trim();
    setState(() => _emailError = AuthValidators.validateEmail(email) ?? (email.toLowerCase() == _current.toLowerCase() ? 'Bu zaten şu anki adresin.' : null));
    if (_emailError != null || _busy) return;
    setState(() => _busy = true);
    try {
      await _auth.updateUser(UserAttributes(email: email));
      if (mounted) setState(() => _sent = true);
    } catch (e) {
      if (mounted) setState(() => _emailError = AuthErrorMapper.map(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() async {
    setState(() {
      _newError = _newDone || _new.text.length >= 6 ? null : 'Kodun tamamını yaz.';
      _oldError = _oldDone || _old.text.length >= 6 ? null : 'Kodun tamamını yaz.';
    });
    if (_busy || _newError != null || _oldError != null) return;
    setState(() => _busy = true);
    try {
      if (!_oldDone) {
        try {
          await _auth.verifyOTP(email: _current, token: _old.text, type: OtpType.emailChange);
          _oldDone = true;
        } catch (e) {
          _oldError = AuthErrorMapper.map(e);
        }
      }
      if (!_newDone) {
        try {
          await _auth.verifyOTP(email: _email.text.trim(), token: _new.text, type: OtpType.emailChange);
          _newDone = true;
        } catch (e) {
          _newError = AuthErrorMapper.map(e);
        }
      }
      if (!_newDone || !_oldDone) return;
      await _auth.refreshSession();
      await AccountSwitcher.rememberCurrent();
      if (!mounted) return;
      showMessage(context, 'E-postan değişti.');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) showMessage(context, AuthErrorMapper.map(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: const PageHeader(title: 'E-postanı değiştir'),
        body: ListView(padding: const EdgeInsets.fromLTRB(24, 12, 24, 24), children: [
          Text(_sent ? 'Güvenliğin için iki adrese de kod gönderdik. Kodları aşağıya yaz.' : 'Şu anki adresin: $_current', style: const TextStyle(fontSize: 17)),
          const SizedBox(height: 22),
          if (!_sent)
            TextField(controller: _email, autofocus: true, keyboardType: TextInputType.emailAddress, onSubmitted: (_) => _send(), decoration: InputDecoration(labelText: 'Yeni e-posta', errorText: _emailError, errorMaxLines: 3))
          else ...[
            for (final (c, label, error, done) in [(_old, '$_current adresine gelen kod', _oldError, _oldDone), (_new, '${_email.text.trim()} adresine gelen kod', _newError, _newDone)])
              Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: TextField(
                  controller: c,
                  enabled: !done && !_busy,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
                  decoration: InputDecoration(labelText: label, errorText: error, errorMaxLines: 3, suffixIcon: done ? const Icon(Icons.check_circle_rounded) : null),
                ),
              ),
          ],
          const SizedBox(height: 18),
          FilledButton(onPressed: _busy ? null : (_sent ? _verify : _send), child: Text(_busy ? 'Bekle' : _sent ? 'Değiştir' : 'Kod gönder')),
        ]),
      );
}
