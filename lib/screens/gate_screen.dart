import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

class GateScreen extends StatefulWidget {
  const GateScreen({super.key});
  @override
  State<GateScreen> createState() => _GateState();
}

class _GateState extends State<GateScreen> {
  @override
  void initState() {
    super.initState();
    _go();
  }

  Future<void> _go() async {
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    context.go(
      (p.getBool('onboarding_done') ?? false) ? '/home' : '/onboarding',
    );
  }

  @override
  Widget build(BuildContext c) => const Scaffold(
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.sports_baseball, size: 72),
          SizedBox(height: 18),
          Text(
            'BASEBALL',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900),
          ),
          SizedBox(height: 20),
          CircularProgressIndicator(),
        ],
      ),
    ),
  );
}
