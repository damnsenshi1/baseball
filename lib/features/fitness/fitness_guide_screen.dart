import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/session/user_prefs.dart';
import '../../core/qa/qa_diagnostics.dart';

class FitnessGuideScreen extends StatefulWidget {
  const FitnessGuideScreen({super.key});

  @override
  State<FitnessGuideScreen> createState() => _FitnessGuideScreenState();
}

class _FitnessGuideScreenState extends State<FitnessGuideScreen> {
  static const _prefsKey = 'fitness_lab_v2';
  static const goals = ['Genel Fitness', 'Güç', 'Kas Kazanımı', 'Dayanıklılık'];
  static const activityTypes = ['Fitness', 'Koşu', 'Yürüyüş', 'Bisiklet', 'Yüzme', 'Mobilite', 'Diğer'];

  String goal = 'Genel Fitness';
  int weeklyTarget = 150;
  List<Map<String, dynamic>> sessions = [];
  Map<String, double> prs = {};
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final raw = await UserPrefs.getString(_prefsKey);
    if (raw != null) {
      try {
        final data = jsonDecode(raw) as Map<String, dynamic>;
        goal = (data['goal'] ?? goal).toString();
        weeklyTarget = (data['weekly_target'] as num?)?.toInt() ?? weeklyTarget;
        sessions = List<Map<String, dynamic>>.from(
          (data['sessions'] as List? ?? const []).map((e) => Map<String, dynamic>.from(e as Map)),
        );
        prs = Map<String, double>.from(
          (data['prs'] as Map? ?? const {}).map((k, v) => MapEntry(k.toString(), (v as num).toDouble())),
        );
      } catch (_) {}
    }
    if (mounted) {
      setState(() => loading = false);
    }
  }

  Future<void> _persist() => UserPrefs.setString(
        _prefsKey,
        jsonEncode({
          'goal': goal,
          'weekly_target': weeklyTarget,
          'sessions': sessions.take(120).toList(),
          'prs': prs,
        }),
      );

  DateTime? _dateOf(Map<String, dynamic> session) => DateTime.tryParse((session['date'] ?? '').toString());

  List<Map<String, dynamic>> get weekSessions {
    final since = DateTime.now().subtract(const Duration(days: 7));
    return sessions.where((s) {
      final d = _dateOf(s);
      return d != null && d.isAfter(since);
    }).toList();
  }

  int get weekMinutes => weekSessions.fold<int>(0, (a, b) => a + ((b['minutes'] as num?)?.toInt() ?? 0));

  int get todayMinutes {
    final now = DateTime.now();
    return sessions.where((s) {
      final d = _dateOf(s);
      return d != null && d.year == now.year && d.month == now.month && d.day == now.day;
    }).fold<int>(0, (a, b) => a + ((b['minutes'] as num?)?.toInt() ?? 0));
  }

  int get streak {
    final days = <String>{};
    for (final s in sessions) {
      final d = _dateOf(s);
      if (d != null) days.add('${d.year}-${d.month}-${d.day}');
    }
    var count = 0;
    var cursor = DateTime.now();
    for (var i = 0; i < 365; i++) {
      final key = '${cursor.year}-${cursor.month}-${cursor.day}';
      if (!days.contains(key)) {
        if (i == 0) {
          cursor = cursor.subtract(const Duration(days: 1));
          continue;
        }
        break;
      }
      count++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return count;
  }

  List<String> get recommendation => switch (goal) {
        'Güç' => const [
            'Haftada 3 ana direnç antrenmanı',
            'Temel hareketlerde kontrollü progresyon',
            'Ağır günlerin arasına toparlanma koy',
          ],
        'Kas Kazanımı' => const [
            'Haftada 3–5 direnç seansı',
            'Kas grubu başına düzenli çalışma hacmi',
            'Uyku ve beslenmeyi antrenman kadar önemse',
          ],
        'Dayanıklılık' => const [
            'Haftada 2 kolay + 1 tempo/kısa yoğunluk seansı',
            'Yükü haftadan haftaya kademeli artır',
            'Kolay günleri gerçekten kolay tut',
          ],
        _ => const [
            'Haftada 2–3 direnç antrenmanı',
            'Düzenli yürüyüş veya kardiyo',
            'Mobilite + toparlanma günü ekle',
          ],
      };

  @override
  Widget build(BuildContext context) {
    QaDiagnostics.markArea('Fitness Lab');
    if (loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final scheme = Theme.of(context).colorScheme;
    final progress = weeklyTarget <= 0 ? 0.0 : (weekMinutes / weeklyTarget).clamp(0.0, 1.0);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Fitness Lab', style: TextStyle(fontWeight: FontWeight.w900)),
        actions: [
          IconButton(onPressed: _editGoal, tooltip: 'Hedefi düzenle', icon: const Icon(Icons.tune_rounded)),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addSession,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Antrenman ekle'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [scheme.primary, scheme.tertiary]),
              borderRadius: BorderRadius.circular(26),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.monitor_heart_outlined, color: Colors.white, size: 30),
              const SizedBox(height: 12),
              const Text('Haftalık hareket özeti', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 23)),
              const SizedBox(height: 4),
              Text(goal, style: const TextStyle(color: Colors.white70)),
              const SizedBox(height: 16),
              LinearProgressIndicator(value: progress, minHeight: 9, borderRadius: BorderRadius.circular(99), color: Colors.white, backgroundColor: Colors.white24),
              const SizedBox(height: 9),
              Text('$weekMinutes / $weeklyTarget dk', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
            ]),
          ),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: _metric(context, 'Bugün', '$todayMinutes dk', Icons.today_rounded)),
            const SizedBox(width: 10),
            Expanded(child: _metric(context, '7 gün', '${weekSessions.length} seans', Icons.calendar_view_week_rounded)),
            const SizedBox(width: 10),
            Expanded(child: _metric(context, 'Seri', '$streak gün', Icons.local_fire_department_rounded)),
          ]),
          const SizedBox(height: 16),
          _sectionTitle('Bugün ne yapayım?', Icons.auto_awesome_rounded),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(children: [
                for (final item in recommendation)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.check_circle_outline_rounded, color: scheme.primary),
                    title: Text(item),
                  ),
              ]),
            ),
          ),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: _sectionTitle('Son aktiviteler', Icons.history_rounded)),
            TextButton(onPressed: sessions.isEmpty ? null : _clearHistory, child: const Text('Temizle')),
          ]),
          if (sessions.isEmpty)
            const Card(child: Padding(padding: EdgeInsets.all(24), child: Center(child: Text('Henüz antrenman kaydı yok. İlk seansını ekle.'))))
          else
            ...sessions.take(8).map(_sessionTile),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: _sectionTitle('Kişisel rekorlar', Icons.emoji_events_outlined)),
            TextButton.icon(onPressed: _editPr, icon: const Icon(Icons.add, size: 18), label: const Text('Ekle')),
          ]),
          if (prs.isEmpty)
            const Card(child: Padding(padding: EdgeInsets.all(18), child: Text('5K süresi, squat/bench gibi kendi takip etmek istediğin rekorları ekleyebilirsin.')))
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: prs.entries.map((e) => Chip(label: Text('${e.key}: ${_formatNumber(e.value)}'))).toList(),
            ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Fitness Lab genel aktivite ve performans takibi içindir; tıbbi değerlendirme veya kişiye özel tedavi yerine geçmez.',
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _metric(BuildContext context, String label, String value, IconData icon) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(children: [
          Icon(icon, size: 20),
          const SizedBox(height: 6),
          Text(value, maxLines: 1, style: const TextStyle(fontWeight: FontWeight.w900)),
          const SizedBox(height: 2),
          Text(label, style: Theme.of(context).textTheme.labelSmall),
        ]),
      );

  Widget _sectionTitle(String title, IconData icon) => Row(children: [
        Icon(icon, size: 21),
        const SizedBox(width: 8),
        Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
      ]);

  Widget _sessionTile(Map<String, dynamic> session) {
    final d = _dateOf(session);
    final minutes = (session['minutes'] as num?)?.toInt() ?? 0;
    final type = (session['type'] ?? 'Aktivite').toString();
    return Card(
      child: ListTile(
        leading: const CircleAvatar(child: Icon(Icons.directions_run_rounded)),
        title: Text(type, style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text(d == null ? '$minutes dk' : '$minutes dk • ${d.day}.${d.month}.${d.year}'),
        trailing: IconButton(
          tooltip: 'Sil',
          onPressed: () async {
            setState(() => sessions.remove(session));
            await _persist();
          },
          icon: const Icon(Icons.delete_outline_rounded),
        ),
      ),
    );
  }

  Future<void> _editGoal() async {
    var nextGoal = goal;
    var nextTarget = weeklyTarget.toDouble();
    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => StatefulBuilder(builder: (sheet, setSheet) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Fitness hedefin', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final x in goals) ChoiceChip(label: Text(x), selected: nextGoal == x, onSelected: (_) => setSheet(() => nextGoal = x)),
                ]),
                const SizedBox(height: 18),
                Text('Haftalık hedef: ${nextTarget.round()} dakika', style: const TextStyle(fontWeight: FontWeight.w800)),
                Slider(min: 60, max: 420, divisions: 12, value: nextTarget.clamp(60, 420), onChanged: (v) => setSheet(() => nextTarget = v)),
                SizedBox(width: double.infinity, child: FilledButton(onPressed: () => Navigator.pop(sheet, true), child: const Text('Kaydet'))),
              ]),
            ),
          )),
    );
    if (ok == true) {
      setState(() { goal = nextGoal; weeklyTarget = nextTarget.round(); });
      await _persist();
    }
  }

  Future<void> _addSession() async {
    QaDiagnostics.markArea('Fitness Session Editor');
    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _SessionEditorSheet(activityTypes: activityTypes),
    );
    if (result != null && mounted) {
      setState(() => sessions.insert(0, result));
      await _persist();
      QaDiagnostics.markEvent('fitness_session_saved');
    }
  }

  Future<void> _editPr() async {
    QaDiagnostics.markArea('Fitness PR Editor');
    final result = await showDialog<MapEntry<String, double>>(
      context: context,
      builder: (_) => const _PrEditorDialog(),
    );
    if (result != null && mounted) {
      setState(() => prs[result.key] = result.value);
      await _persist();
      QaDiagnostics.markEvent('fitness_pr_saved');
    }
  }

  Future<void> _clearHistory() async {
    final yes = await showDialog<bool>(context: context, builder: (d) => AlertDialog(
      title: const Text('Aktivite geçmişini temizle?'),
      content: const Text('Bu işlem yalnız Fitness Lab kayıtlarını temizler.'),
      actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Vazgeç')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Temizle'))],
    ));
    if (yes == true) {
      setState(() => sessions = []);
      await _persist();
    }
  }

  String _formatNumber(double n) => n == n.roundToDouble() ? n.round().toString() : n.toStringAsFixed(1);
}

class _SessionEditorSheet extends StatefulWidget {
  const _SessionEditorSheet({required this.activityTypes});
  final List<String> activityTypes;

  @override
  State<_SessionEditorSheet> createState() => _SessionEditorSheetState();
}

class _SessionEditorSheetState extends State<_SessionEditorSheet> {
  late String _type;
  final _minutes = TextEditingController(text: '30');
  final _formKey = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    _type = widget.activityTypes.first;
  }

  @override
  void dispose() {
    _minutes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(18, 0, 18, 18 + MediaQuery.viewInsetsOf(context).bottom),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Antrenman kaydı', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _type,
                decoration: const InputDecoration(labelText: 'Aktivite'),
                items: widget.activityTypes.map((x) => DropdownMenuItem(value: x, child: Text(x))).toList(),
                onChanged: (v) => setState(() => _type = v ?? _type),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _minutes,
                autofocus: false,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(labelText: 'Süre (dakika)', helperText: '1–600 dakika'),
                validator: (value) {
                  final m = int.tryParse((value ?? '').trim()) ?? 0;
                  return m < 1 || m > 600 ? '1 ile 600 arasında bir süre gir.' : null;
                },
                onFieldSubmitted: (_) => _save(),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  icon: const Icon(Icons.check_rounded),
                  label: const Text('Kaydet'),
                  onPressed: _save,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _save() {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    final m = int.parse(_minutes.text.trim());
    Navigator.pop(context, <String, dynamic>{
      'type': _type,
      'minutes': m,
      'date': DateTime.now().toIso8601String(),
    });
  }
}

class _PrEditorDialog extends StatefulWidget {
  const _PrEditorDialog();

  @override
  State<_PrEditorDialog> createState() => _PrEditorDialogState();
}

class _PrEditorDialogState extends State<_PrEditorDialog> {
  final _name = TextEditingController();
  final _value = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _name.dispose();
    _value.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Kişisel rekor ekle'),
      content: Form(
        key: _formKey,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextFormField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Örn. 5K / Bench / Squat'),
            validator: (v) => (v ?? '').trim().isEmpty ? 'Rekor adı gir.' : null,
          ),
          const SizedBox(height: 8),
          TextFormField(
            controller: _value,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Değer'),
            validator: (v) {
              final n = double.tryParse((v ?? '').replaceAll(',', '.'));
              return n == null || n <= 0 ? 'Geçerli bir değer gir.' : null;
            },
            onFieldSubmitted: (_) => _save(),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
        FilledButton(onPressed: _save, child: const Text('Kaydet')),
      ],
    );
  }

  void _save() {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    Navigator.pop(
      context,
      MapEntry(_name.text.trim(), double.parse(_value.text.replaceAll(',', '.'))),
    );
  }
}

