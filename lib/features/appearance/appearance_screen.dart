import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/bb.dart';
import '../../providers/app_settings_provider.dart';

class AppearanceScreen extends ConsumerWidget {
  const AppearanceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appSettingsProvider);
    final n = ref.read(appSettingsProvider.notifier);
    Widget mode(String title, String note, ThemeMode m) => SettingRow(title, note: note, trailing: Icon(s.themeMode == m ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded), onTap: () => n.setTheme(m));
    return Scaffold(
      appBar: const PageHeader(title: 'Görünüm'),
      body: ListView(children: [
        mode('Açık', 'Beyaz zemin, lacivert yazı', ThemeMode.light),
        mode('Koyu', 'Gece lacivertinde', ThemeMode.dark),
        mode('Telefonla aynı', 'Telefonun açık ya da koyu ayarını izler', ThemeMode.system),
        SwitchListTile(
          title: const Text('Tam siyah'),
          subtitle: const Text('Koyu görünümde zemini siyah yapar.'),
          value: s.amoled,
          onChanged: s.themeMode == ThemeMode.light ? null : (v) => n.setThemePack(v ? ThemePacks.amoled : ThemePacks.baseball),
        ),
        const SectionTitle('Yazı boyutu'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            const Text('A', style: TextStyle(fontSize: 14), textScaler: TextScaler.noScaling),
            Expanded(child: Slider(value: s.textScale.clamp(.85, 1.3), min: .85, max: 1.3, divisions: 9, onChanged: n.setTextScale)),
            const Text('A', style: TextStyle(fontSize: 26), textScaler: TextScaler.noScaling),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Avatar(name: 'Emre Mutlu', size: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Emre Mutlu', style: Theme.of(context).textTheme.titleMedium),
                Text('Yazılar uygulamanın her yerinde bu boyda görünür.', style: Theme.of(context).textTheme.bodyLarge),
              ]),
            ),
          ]),
        ),
      ]),
    );
  }
}
