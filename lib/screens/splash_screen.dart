import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/branding/baseball_wordmark.dart';
import '../core/design/bb.dart';
import '../core/system_bars.dart';
import '../features/profile/data/profile_repository.dart';
import 'auth_screen.dart' show enterApp;

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});
  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    if (_failed) setState(() => _failed = false);
    // Router hazır olmadan yönlendirme yapılmaz.
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;
    if (Supabase.instance.client.auth.currentSession == null) return context.go('/auth');
    try {
      await enterApp(context, ProfileRepository()).timeout(const Duration(seconds: 15));
    } on AuthException {
      if (mounted) context.go('/auth');
    } catch (_) {
      // İnternet yoksa kurulumu baştan sordurma; yeniden denet.
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: systemBars(Brightness.light),
        child: Scaffold(
          backgroundColor: Palet.cream,
          body: SizedBox.expand(
            child: CustomPaint(
              painter: const StitchPainter(),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                const BaseballWordmark(height: 110),
                const SizedBox(height: 28),
                SizedBox(
                  height: 96,
                  child: _failed
                      ? Column(children: [
                          const Text('Bağlantı kurulamadı', style: TextStyle(color: Palet.navy, fontSize: 16, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 10),
                          FilledButton(style: FilledButton.styleFrom(backgroundColor: Palet.navy, foregroundColor: Palet.cream), onPressed: _start, child: const Text('Tekrar dene')),
                        ])
                      : const Align(alignment: Alignment.topCenter, child: SizedBox.square(dimension: 26, child: CircularProgressIndicator(color: Palet.navy, strokeWidth: 2.4))),
                ),
              ]),
            ),
          ),
        ),
      );
}
