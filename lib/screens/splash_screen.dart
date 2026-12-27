import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../features/profile/data/profile_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../features/moderation/sanction_screen.dart';
import '../core/branding/baseball_wordmark.dart';
import '../core/push/fcm_push_service.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    _checkSession();
  }

  Future<void> _checkSession() async {
    await Future.delayed(const Duration(milliseconds: 700));
    final prefs=await SharedPreferences.getInstance();
    final remember=prefs.getBool('remember_me')??true;
    if(!remember && Supabase.instance.client.auth.currentSession!=null){await FcmPushService.unregisterCurrentDevice();await Supabase.instance.client.auth.signOut();}
    final session = Supabase.instance.client.auth.currentSession;
    if (session == null) {
      if (mounted) context.go('/auth');
      return;
    }

    final sanction=await activeBlockingSanction();
    if(sanction!=null){if(mounted)context.go('/sanction',extra:sanction);return;}
    try {
      final profile = await ProfileRepository().getCurrentProfile();
      final onboardingCompleted = profile?['onboarding_completed'] == true;
      if (mounted) {
        context.go(onboardingCompleted ? '/home' : '/onboarding');
      }
    } catch (_) {
      if (mounted) {
        context.go('/onboarding');
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF171126), Color(0xFF6D28D9), Color(0xFF2563EB)],
        ),
      ),
      child: SafeArea(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 250,
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .96),
                borderRadius: BorderRadius.circular(28),
                boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 30, offset: Offset(0, 12))],
              ),
              child: const BaseballWordmark(height: 72, color: Color(0xFF082D52)),
            ),
            const SizedBox(height: 24),
            const Text(
              'Spor burada yaşanır.',
              style: TextStyle(color: Colors.white70, fontSize: 16),
            ),
            const SizedBox(height: 54),
            const SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(
                color: Colors.white,
                strokeWidth: 2,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
