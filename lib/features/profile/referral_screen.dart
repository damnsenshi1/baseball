import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ReferralScreen extends StatefulWidget {
  const ReferralScreen({super.key});

  @override
  State<ReferralScreen> createState() => _ReferralScreenState();
}

class _ReferralScreenState extends State<ReferralScreen> {
  String? _code;
  bool _loading = true;
  final _redeem = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _redeem.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final value = await Supabase.instance.client.rpc('my_referral_code');
      _code = value?.toString();
    } catch (_) {
      _code = null;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _redeemCode() async {
    final code = _redeem.text.trim();
    if (code.isEmpty) return;
    try {
      final value = await Supabase.instance.client.rpc(
        'redeem_referral_code',
        params: {'p_code': code},
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(value == true
              ? 'Davet kodu hesabına bağlandı. Hoş geldin!'
              : 'Bu kod kullanılamadı veya daha önce bir kod kullandın.'),
        ),
      );
      if (value == true) _redeem.clear();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Davet kodu kaydedilemedi: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Arkadaşını Davet Et')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [scheme.primaryContainer, scheme.surfaceContainerHigh],
                  ),
                  borderRadius: BorderRadius.circular(26),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.group_add_rounded, size: 38),
                    const SizedBox(height: 12),
                    const Text(
                      'Tribünü büyüt',
                      style: TextStyle(fontSize: 25, fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Arkadaşlarını BASEBALL’a getir. Davet başarımları ve Season One ödülleri zamanla burada açılacak.',
                    ),
                    const SizedBox(height: 18),
                    if (_loading)
                      const LinearProgressIndicator()
                    else
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: scheme.surface,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Row(children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('DAVET KODUN', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 11, fontWeight: FontWeight.w800)),
                                Text(_code ?? 'Backend migration gerekli', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: 1.4)),
                              ],
                            ),
                          ),
                          IconButton.filledTonal(
                            onPressed: _code == null
                                ? null
                                : () => Share.share(
                                      'BASEBALL’a gel ⚾ Davet kodum: $_code',
                                      subject: 'BASEBALL daveti',
                                    ),
                            icon: const Icon(Icons.ios_share_rounded),
                          ),
                        ]),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _redeem,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Bir arkadaşının davet kodu',
                  prefixIcon: Icon(Icons.confirmation_number_outlined),
                ),
              ),
              const SizedBox(height: 9),
              FilledButton.tonal(
                onPressed: _redeemCode,
                child: const Text('Kodu kullan'),
              ),
              const SizedBox(height: 20),
              const ListTile(
                leading: Icon(Icons.workspace_premium_rounded),
                title: Text('Season One'),
                subtitle: Text('İlk kullanıcı statüsü satın alınamaz ve kalıcıdır.'),
              ),
              const ListTile(
                leading: Icon(Icons.shield_outlined),
                title: Text('Spam koruması'),
                subtitle: Text('Sadece gerçek hesap aktivitesi referral ödülüne sayılacak.'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
