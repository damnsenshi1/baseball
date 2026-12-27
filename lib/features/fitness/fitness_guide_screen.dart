import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/design/bb.dart';
import '../../core/session/user_prefs.dart';

class FitnessGuideScreen extends StatefulWidget {
  const FitnessGuideScreen({super.key});

  @override
  State<FitnessGuideScreen> createState() => _FitnessGuideScreenState();
}

class _FitnessGuideScreenState extends State<FitnessGuideScreen> {
  static const _prefsKey = 'fitness_lab_v2';
  static const goals = ['Formda kalmak', 'Güçlenmek', 'Kas kazanmak', 'Dayanıklılık'];
  static const activityTypes = ['Takım antrenmanı', 'Maç', 'Koşu', 'Ağırlık', 'Yürüyüş', 'Bisiklet', 'Yüzme', 'Esneme', 'Diğer'];

  String goal = 'Formda kalmak';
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
        final saved = '${data['goal']}';
        if (goals.contains(saved)) goal = saved;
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
        'Güçlenmek' => const [
            'Haftada 3 gün ağırlık çalış',
            'Temel hareketlerde ağırlığı azar azar artır',
            'Ağır günlerin arasında dinlen',
          ],
        'Kas kazanmak' => const [
            'Haftada 3–5 gün ağırlık çalış',
            'Her kas grubunu haftada iki kez çalıştır',
            'Uykuna antrenman kadar özen göster',
          ],
        'Dayanıklılık' => const [
            'Haftada 2 kolay, 1 tempolu gün yap',
            'Süreyi haftadan haftaya azar azar uzat',
            'Kolay günlerde konuşabilecek tempoda kal',
          ],
        _ => const [
            'Haftada 2–3 gün ağırlık çalış',
            'Aralarda yürü ya da hafif koş',
            'Bir günü esneme ve dinlenmeye ayır',
          ],
      };

  @override
  Widget build(BuildContext context) {
    if (loading) return const Scaffold(appBar: PageHeader(title: 'Antrenman'), body: Center(child: CircularProgressIndicator()));
    final t = Theme.of(context).textTheme;
    final left = weeklyTarget - weekMinutes;
    return Scaffold(
      appBar: PageHeader(title: 'Antrenman', actions: [TextButton(onPressed: _editGoal, child: const Text('Hedefim'))]),
      body: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
        NavyPanel(
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('$weekMinutes dakika', style: display(50, color: Palet.cream, height: 1)),
            const SizedBox(height: 4),
            Text(left > 0 ? 'Son 7 günde. Hedefine $left dakika kaldı.' : 'Son 7 günde. Haftalık hedefini tamamladın.', style: const TextStyle(fontSize: 16)),
            const SizedBox(height: 14),
            ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: (weekMinutes / weeklyTarget).clamp(0, 1).toDouble(), minHeight: 10, backgroundColor: Colors.white24, color: Palet.cream)),
            const SizedBox(height: 12),
            Text('Bugün $todayMinutes dakika, bu hafta ${weekSessions.length} antrenman, $streak gün seri', style: const TextStyle(fontSize: 14.5)),
          ]),
        ),
        SectionTitle('Hedefin: ${goal.toLowerCase()}'),
        for (final x in recommendation) Padding(padding: const EdgeInsets.fromLTRB(16, 5, 16, 5), child: Text(x, style: t.bodyLarge)),
        SectionTitle('Son antrenmanların', action: sessions.isEmpty ? '' : 'Temizle', onAction: _clearHistory),
        if (sessions.isEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text('Bugünkü antrenmanını ekle, haftan burada birikir.', style: t.bodyLarge)),
        for (final s in sessions.take(10)) _session(s),
        SectionTitle('Rekorların', action: 'Ekle', onAction: _addRecord),
        if (prs.isEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text('5 kilometre süren ya da kaldırdığın en yüksek ağırlık gibi rekorlarını yaz.', style: t.bodyLarge)),
        for (final e in prs.entries)
          ListTile(
            title: Text(e.key),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(e.value == e.value.roundToDouble() ? '${e.value.round()}' : e.value.toStringAsFixed(1).replaceAll('.', ','), style: display(24)),
              IconButton(
                tooltip: 'Rekoru sil',
                icon: const Icon(Icons.close_rounded),
                onPressed: () {
                  setState(() => prs.remove(e.key));
                  _persist();
                },
              ),
            ]),
          ),
        Padding(padding: const EdgeInsets.fromLTRB(16, 26, 16, 0), child: Text('Kayıtların yalnızca bu telefonda durur. Buradaki öneriler geneldir, doktor ya da antrenör tavsiyesinin yerine geçmez.', style: t.bodySmall)),
      ]),
      bottomNavigationBar: SafeArea(minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12), child: FilledButton(onPressed: _addSession, child: const Text('Antrenman ekle'))),
    );
  }

  Widget _session(Map<String, dynamic> s) {
    final d = _dateOf(s);
    return ListTile(
      title: Text('${s['type'] ?? 'Antrenman'}'),
      subtitle: Text('${s['minutes'] ?? 0} dakika${d == null ? '' : ', ${d.day}.${d.month.toString().padLeft(2, '0')}.${d.year}'}'),
      trailing: IconButton(
        tooltip: 'Antrenmanı sil',
        icon: const Icon(Icons.close_rounded),
        onPressed: () {
          setState(() => sessions.remove(s));
          _persist();
        },
      ),
    );
  }

  Future<void> _editGoal() async {
    var g = goal;
    var m = weeklyTarget.toDouble();
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, set) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Hedefin ne?', style: Theme.of(sheet).textTheme.headlineSmall),
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [for (final x in goals) ChoiceChip(label: Text(x), selected: x == g, onSelected: (_) => set(() => g = x))]),
              const SizedBox(height: 20),
              Text('Haftada ${m.round()} dakika', style: Theme.of(sheet).textTheme.titleMedium),
              Slider(min: 60, max: 420, divisions: 12, value: m.clamp(60, 420), onChanged: (v) => set(() => m = v)),
              const SizedBox(height: 8),
              SizedBox(width: double.infinity, child: FilledButton(onPressed: () => Navigator.pop(sheet, true), child: const Text('Kaydet'))),
            ]),
          ),
        ),
      ),
    );
    if (ok != true) return;
    setState(() {
      goal = g;
      weeklyTarget = m.round();
    });
    await _persist();
  }

  Future<void> _addSession() async {
    var type = activityTypes.first;
    var m = 45.0;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, set) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Ne yaptın?', style: Theme.of(sheet).textTheme.headlineSmall),
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [for (final x in activityTypes) ChoiceChip(label: Text(x), selected: x == type, onSelected: (_) => set(() => type = x))]),
              const SizedBox(height: 20),
              Text('${m.round()} dakika', style: display(34)),
              Slider(min: 5, max: 180, divisions: 35, value: m, onChanged: (v) => set(() => m = v)),
              const SizedBox(height: 8),
              SizedBox(width: double.infinity, child: FilledButton(onPressed: () => Navigator.pop(sheet, true), child: const Text('Ekle'))),
            ]),
          ),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => sessions.insert(0, {'type': type, 'minutes': m.round(), 'date': DateTime.now().toIso8601String()}));
    await _persist();
  }

  Future<void> _addRecord() async {
    final name = await askText(context, title: 'Hangi rekor?', hint: 'Örneğin: 5 kilometre, dakika', yes: 'Devam et');
    if (name == null || !mounted) return;
    final value = await askText(context, title: name, hint: 'Yalnızca sayı yaz', yes: 'Kaydet', max: 10);
    if (value == null || !mounted) return;
    final n = double.tryParse(value.replaceAll(',', '.'));
    if (n == null || n <= 0) return showMessage(context, 'Rekoru sayı olarak yaz, örneğin 24,5.');
    setState(() => prs[name] = n);
    await _persist();
  }

  Future<void> _clearHistory() async {
    if (!await askConfirm(context, title: 'Antrenmanların silinsin mi?', yes: 'Sil', danger: true)) return;
    setState(() => sessions = []);
    await _persist();
  }
}
