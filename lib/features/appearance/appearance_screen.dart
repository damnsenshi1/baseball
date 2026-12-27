import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/modern_widgets.dart';
import '../../core/design/tokens.dart';
import '../../providers/app_settings_provider.dart';

/// Modül 2 — Tema ve kişiselleştirme ekranı.
class AppearanceScreen extends ConsumerWidget {
  const AppearanceScreen({super.key});

  static const _accentChoices = <Color?>[
    null,
    Color(0xFF6D4AFF),
    Color(0xFFE53935),
    Color(0xFF1E88E5),
    Color(0xFF43A047),
    Color(0xFFFB8C00),
    Color(0xFF00ACC1),
    Color(0xFFD81B60),
    Color(0xFFFDD835),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appSettingsProvider);
    final notifier = ref.read(appSettingsProvider.notifier);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Görünüm')),
      body: ListView(
        padding: const EdgeInsets.all(AppTokens.s16),
        children: [
          Text('Tema Modu', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: AppTokens.s8),
          SegmentedButton<ThemeMode>(
            segments: const [
              ButtonSegment(
                  value: ThemeMode.system,
                  label: Text('Sistem'),
                  icon: Icon(Icons.settings_suggest_outlined)),
              ButtonSegment(
                  value: ThemeMode.light,
                  label: Text('Açık'),
                  icon: Icon(Icons.light_mode_outlined)),
              ButtonSegment(
                  value: ThemeMode.dark,
                  label: Text('Koyu'),
                  icon: Icon(Icons.dark_mode_outlined)),
            ],
            selected: {settings.themeMode},
            onSelectionChanged: (s) => notifier.setTheme(s.first),
          ),
          const SizedBox(height: AppTokens.s24),
          Text('Tema Paketi', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: AppTokens.s8),
          Wrap(
            spacing: AppTokens.s8,
            runSpacing: AppTokens.s8,
            children: [
              for (final pack in ThemePacks.all)
                ChoiceChip(
                  avatar: CircleAvatar(
                    backgroundColor: ThemePacks.seed(pack),
                    radius: 8,
                  ),
                  label: Text(ThemePacks.label(pack)),
                  selected: settings.themePack == pack,
                  onSelected: (_) => notifier.setThemePack(pack),
                ),
            ],
          ),
          const SizedBox(height: AppTokens.s24),
          Text('Vurgu Rengi', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: AppTokens.s8),
          Wrap(
            spacing: AppTokens.s12,
            runSpacing: AppTokens.s12,
            children: [
              for (final color in _accentChoices)
                InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => notifier.setAccentColor(color),
                  child: CircleAvatar(
                    radius: 20,
                    backgroundColor:
                        color ?? ThemePacks.seed(settings.themePack),
                    child: (color == null && settings.accentColor == 0) ||
                            (color != null &&
                                settings.accentColor == color.toARGB32())
                        ? const Icon(Icons.check, color: Colors.white)
                        : color == null
                            ? const Icon(Icons.auto_awesome,
                                size: 16, color: Colors.white70)
                            : null,
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppTokens.s24),
          Text('Kart Stili', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: AppTokens.s8),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'rounded', label: Text('Yuvarlak')),
              ButtonSegment(value: 'sharp', label: Text('Keskin')),
              ButtonSegment(value: 'glass', label: Text('Cam')),
            ],
            selected: {settings.cardStyle},
            onSelectionChanged: (s) => notifier.setCardStyle(s.first),
          ),
          const SizedBox(height: AppTokens.s24),
          Text('Animasyon Seviyesi',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: AppTokens.s8),
          SegmentedButton<AnimationLevel>(
            segments: const [
              ButtonSegment(value: AnimationLevel.none, label: Text('Kapalı')),
              ButtonSegment(
                  value: AnimationLevel.reduced, label: Text('Azaltılmış')),
              ButtonSegment(value: AnimationLevel.full, label: Text('Tam')),
            ],
            selected: {settings.animationLevel},
            onSelectionChanged: (s) => notifier.setAnimationLevel(s.first),
          ),
          const SizedBox(height: AppTokens.s24),
          Text('Yazı Boyutu', style: Theme.of(context).textTheme.titleMedium),
          Slider(
            value: settings.textScale,
            min: 0.85,
            max: 1.3,
            divisions: 9,
            label: '${(settings.textScale * 100).round()}%',
            onChanged: (v) => notifier.setTextScale(v),
          ),
          const SizedBox(height: AppTokens.s16),
          ModernCard(
            gradient: AppTokens.primaryGradient(scheme),
            child: const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.sports_baseball, color: Colors.white),
              title: Text('Önizleme',
                  style: TextStyle(
                      color: Colors.white, fontWeight: FontWeight.bold)),
              subtitle: Text('Tema tercihlerin hesabına kaydedilir.',
                  style: TextStyle(color: Colors.white70)),
            ),
          ),
        ],
      ),
    );
  }
}
