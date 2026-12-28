import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/design/bb.dart';
import '../../core/social/collection_picker.dart';
import '../communities/community_parts.dart' show SportField;
import '../moderation/report_dialog.dart';
import '../moderation/sanction_guard.dart';
import '../v23/v23_social_repository.dart';

class CultureItem {
  const CultureItem(this.key,this.title,this.type,this.sport,this.summary,this.start,this.details,{this.tags=const[]});
  final String key,title,type,sport,summary,start,details;
  final List<String> tags;
}

const cultureCatalog=<CultureItem>[
  CultureItem('blue-lock','Blue Lock','Anime, Manga','Futbol','Ego, rekabet ve golcü psikolojisini yüksek tempoda işler.','Anime ile başla; devam etmek istersen mangaya geç.','Takım oyunundan çok bireysel gelişim ve golcü zihniyetini merkeze alır. Futbol taktiğini karakter rekabetiyle harmanlayan hızlı bir giriş.',tags:['anime','forvet','Japonya']),
  CultureItem('ao-ashi','Ao Ashi','Anime, Manga','Futbol','Taktik, saha görüşü ve altyapı gelişimi.','Daha gerçekçi futbol gelişimi arıyorsan iyi başlangıç.','Altyapı futbolu, pozisyon bilgisi ve oyun görüşüne daha gerçekçi yaklaşır. Blue Lock sonrası farklı bir futbol tonu isteyenlere iyi gider.',tags:['anime','taktik','altyapı']),
  CultureItem('captain-tsubasa','Captain Tsubasa','Anime, Manga','Futbol','Spor anime tarihinin en ikonik futbol serilerinden.','Klasiklere meraklıysan anime/mangadan başlayabilirsin.','Futbol sevgisi, rekabet ve büyük hedefler üzerine kurulu klasik bir spor serisidir.',tags:['klasik','anime']),
  CultureItem('haikyuu','Haikyuu!!','Anime, Manga','Voleybol','Takım oyunu, gelişim ve güçlü maç temposu.','Anime başlangıç için çok erişilebilir.','Pozisyonlar, iletişim ve çalışma disiplinini eğlenceli biçimde anlatır. Voleybola yeni merak salanlar için güçlü giriş kapısı.',tags:['anime','takım']),
  CultureItem('slam-dunk','Slam Dunk','Anime, Manga','Basketbol','Klasik lise basketbolu ve karakter gelişimi.','Klasik spor hikâyesi arıyorsan buradan başla.','Basketbol sevgisinin oluşmasını, takım olmayı ve rekabeti daha gerçekçi bir tonda işler.',tags:['anime','klasik']),
  CultureItem('kuroko','Kuroko no Basket','Anime, Manga','Basketbol','Stilize yetenekler ve yüksek tempolu rekabet.','Gösterişli maçlar istiyorsan uygun.','Gerçekçilikten ziyade tempo ve karakter yetenekleri ön plandadır.',tags:['anime','rekabet']),
  CultureItem('hajime','Hajime no Ippo','Anime, Manga','Dövüş sporları','Boks tekniği, disiplin ve uzun karakter yolculuğu.','Uzun soluklu seri isteyenlere.','Antrenman, teknik gelişim ve ring psikolojisini güçlü karakter hikâyeleriyle birleştirir.',tags:['boks','anime']),
  CultureItem('megalo-box','Megalo Box','Anime','Dövüş sporları','Retro-fütüristik boks atmosferi ve sıradan birinin yükseliş hikâyesi.','Kısa ve sert bir seri isteyenlere.','Boksu stilize bir dünyada, kimlik ve sınıf temalarıyla işler.',tags:['boks','anime']),
  CultureItem('initial-d','Initial D','Anime, Manga','Motor sporları','Touge yarışları, sürüş tekniği ve otomobil kültürü.','Otomobil kültürü seviyorsan direkt gir.','Japon otomobil kültürü, sürüş çizgisi ve mekanik merakını dramatik yarışlarla harmanlar.',tags:['otomobil','anime']),
  CultureItem('yowamushi','Yowamushi Pedal','Anime, Manga','Bisiklet','Yol bisikleti, takım rolleri ve dayanıklılık.','Bisiklet sporuna eğlenceli giriş için.','Uzun etapların takım dinamiklerini ve yarış psikolojisini anlatır.',tags:['bisiklet','anime']),
  CultureItem('major','Major','Anime, Manga','Beyzbol','Çocukluktan profesyonelliğe uzanan beyzbol yolculuğu.','Uzun karakter gelişimi seviyorsan.','Beyzbol kurallarını karakter gelişimiyle birlikte öğrenmek isteyenler için güçlü seçenek.',tags:['beyzbol','anime']),
  CultureItem('one-outs','One Outs','Anime, Manga','Beyzbol','Beyzbol, psikolojik oyunlar ve strateji.','Daha yetişkin ve zihin oyunu ağırlıklı seri arıyorsan.','Saha içi stratejiyi pazarlık, psikoloji ve risk yönetimiyle birleştirir.',tags:['beyzbol','strateji']),
  CultureItem('eyeshield21','Eyeshield 21','Anime, Manga','Amerikan futbolu','Hız, takım rolleri ve Amerikan futboluna eğlenceli giriş.','Kuralları serinin içinde öğrenmek isteyenlere.','Pozisyonları ve oyunun temel dinamiklerini anime temposuyla tanıtır.',tags:['nfl','anime']),
  CultureItem('ping-pong','Ping Pong the Animation','Anime','Masa tenisi','Yetenek, motivasyon ve kimlik üzerine kısa ama yoğun bir seri.','Kısa ve karakter odaklı bir spor işi isteyenlere.','Spor başarısının psikolojik tarafını farklı görsel diliyle işler.',tags:['anime','psikoloji']),
  CultureItem('free','Free!','Anime','Yüzme','Takım bağı, rekabet ve yüzme kültürü.','Karakter ilişkisi ağırlıklı spor anime isteyenlere.','Yüzmeyi takım ve bireysel hedefler üzerinden anlatır.',tags:['yüzme','anime']),
  CultureItem('yuri-ice','Yuri!!! on Ice','Anime','Buz pateni','Performans baskısı ve artistik buz pateni dünyası.','Kısa ve karakter merkezli seri arıyorsan.','Sahne performansı, koç-sporcu ilişkisi ve rekabeti işler.',tags:['buz pateni','anime']),
  CultureItem('fever-pitch','Fever Pitch','Kitap','Futbol','Taraftarlık kültürünü kişisel bir hikâyeyle anlatır.','Tribün kültürüne meraklıysan oku.','Futbolun sadece 90 dakika değil, gündelik hayat ve kimlik üzerindeki etkisini anlamak için iyi bir başlangıç.',tags:['kitap','taraftar']),
  CultureItem('inverting-pyramid','Inverting the Pyramid','Kitap','Futbol','Futbol taktiklerinin tarihsel gelişimi.','Taktik tarihine meraklıysan.','Dizilişlerin ve futbol düşüncesinin nasıl evrildiğini tarihsel bağlamla inceler.',tags:['kitap','taktik']),
  CultureItem('moneyball','Moneyball','Film, Kitap','Beyzbol','Veriyle takım kurma ve geleneksel oyuncu izleme çatışması.','İstatistik seviyorsan buradan başla.','Spor yönetiminde veri kullanımını erişilebilir biçimde anlatır; beyzbol bilmeyenlere de hitap eder.',tags:['film','veri']),
  CultureItem('last-dance','The Last Dance','Belgesel','Basketbol','Jordan dönemi Bulls ve elit rekabet psikolojisi.','NBA tarihine girmek için güçlü seçim.','Takım içi gerilim, liderlik ve 90’lar NBA atmosferini birlikte sunar.',tags:['belgesel','NBA']),
  CultureItem('senna','Senna','Belgesel','Motor sporları','Ayrton Senna’nın kariyeri ve Formula 1 rekabeti.','F1 tarihine meraklıysan izle.','Sporcu karakteri, güvenlik tartışmaları ve pist üstü rekabet üzerinden önemli bir dönemi anlatır.',tags:['F1','belgesel']),
  CultureItem('drive-survive','Formula 1: Drive to Survive','Belgesel, Dizi','Motor sporları','F1 paddock dünyasını ve sezon rekabetini dramatik anlatımla sunar.','Modern F1’e yeni giriyorsan erişilebilir başlangıç.','Takımlar, pilotlar ve sezon içi gerilimleri takip etmeyi kolaylaştırır.',tags:['F1','dizi']),
  CultureItem('friday-night','Friday Night Lights','Dizi','Amerikan futbolu','Takım, kasaba kültürü ve genç sporcuların baskısı.','Karakter odaklı spor dizisi arayanlara.','Saha dışındaki hayatı spor kadar önemseyen uzun soluklu takım hikâyesidir.',tags:['dizi','amerikan futbolu']),
  CultureItem('free-solo','Free Solo','Belgesel','Doğa sporları','Risk, hazırlık ve zihinsel dayanıklılık.','Spor psikolojisi meraklılarına.','Performansın fiziksel tarafı kadar odak, korku yönetimi ve hazırlık sürecini merkeze alır.',tags:['belgesel','doğa']),
  CultureItem('creed','Creed','Film','Dövüş sporları','Boks mirası, antrenman ve yeni nesil bir sporcu hikâyesi.','Dram + boks filmi isteyenlere.','Klasik boks filmi formülünü modern karakter hikâyesiyle birleştirir.',tags:['film','boks']),
];

class SportCultureScreen extends ConsumerStatefulWidget {
  const SportCultureScreen({super.key});
  @override
  ConsumerState<SportCultureScreen> createState() => _CultureState();
}

class _CultureState extends ConsumerState<SportCultureScreen> {
  static const _kinds = ['Hepsi', 'Listem', 'Anime', 'Belgesel', 'Film', 'Dizi', 'Kitap'];
  static const _status = {'plan': 'Sırada', 'watching': 'İzliyorum', 'reading': 'Okuyorum', 'done': 'Bitirdim', 'dropped': 'Bıraktım'};
  final _c = Supabase.instance.client;
  String _kind = 'Hepsi', _sport = '';
  Map<String, Map<String, dynamic>> _mine = {}, _stats = {};
  List<CultureItem> _all = cultureCatalog;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final uid = _c.auth.currentUser?.id;
    if (uid == null) return;
    try {
      final (rows, extra, stats) = await (
        _c.from('culture_user_state').select('item_key,saved,status,rating').eq('user_id', uid),
        _c.from('culture_items').select('key,title,type,sport,summary,details,hidden').order('created_at', ascending: false).then((r) => r, onError: (_) => const <Map<String, dynamic>>[]),
        _c.rpc('culture_stats').then((r) => {for (final e in (r as Map).entries) '${e.key}': Map<String, dynamic>.from(e.value as Map)}).catchError((_) => <String, Map<String, dynamic>>{}),
      ).wait;
      if (!mounted) return;
      final keys = {for (final r in extra) '${r['key']}'};
      setState(() {
        _mine = {for (final r in rows) '${r['item_key']}': r};
        _stats = stats;
        // Yönetimin eklediği ya da düzelttiği yapım, hazır listedekinin yerine geçer.
        _all = [
          for (final r in extra) if (r['hidden'] != true) CultureItem('${r['key']}', '${r['title']}', '${r['type']}', '${r['sport']}', '${r['summary']}', '', '${r['details'] ?? ''}'),
          for (final x in cultureCatalog) if (!keys.contains(x.key)) x,
        ];
      });
    } catch (_) {
      if (mounted) showMessage(context, 'Listen yüklenemedi.', action: 'Tekrar dene', onAction: _load);
    }
  }

  bool _saved(CultureItem x) => _mine[x.key]?['saved'] == true;

  Future<bool> _save(CultureItem x, {bool saved = true, String? status, int? rating}) async {
    final uid = _c.auth.currentUser?.id, old = _mine[x.key] ?? const {};
    if (uid == null) return false;
    final row = {'user_id': uid, 'item_key': x.key, 'saved': saved, 'status': status ?? old['status'] ?? 'plan', 'rating': rating ?? old['rating'], 'updated_at': DateTime.now().toUtc().toIso8601String()};
    try {
      await _c.from('culture_user_state').upsert(row, onConflict: 'user_id,item_key');
      if (mounted) setState(() => _mine[x.key] = row);
      return true;
    } catch (_) {
      if (mounted) showMessage(context, 'Kaydedilemedi. Bağlantını kontrol et.');
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final sports = {for (final x in _all) x.sport}, t = Theme.of(context).textTheme;
    bool fits(CultureItem x) => _sport.isEmpty || x.sport == _sport;
    final list = [for (final x in _all) if ((_kind == 'Hepsi' || (_kind == 'Listem' ? _saved(x) : x.type.contains(_kind))) && fits(x)) x];
    final top = [for (final x in _all) if ((_stats[x.key]?['votes'] as num? ?? 0) > 0) x]..sort((a, b) => (_stats[b.key]!['rating'] as num).compareTo(_stats[a.key]!['rating'] as num));
    final going = [for (final x in _all) if (_saved(x) && const {'watching', 'reading'}.contains(_mine[x.key]?['status'])) x];
    final home = _kind == 'Hepsi' && _sport.isEmpty;
    Widget grid(List<CultureItem> items) => SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 220, mainAxisExtent: 214 + MediaQuery.textScalerOf(context).scale(46), crossAxisSpacing: 14, mainAxisSpacing: 16),
            itemCount: items.length,
            itemBuilder: (_, i) => _tile(items[i]),
          ),
        );
    Widget shelf(String title, List<CultureItem> items) => SliverToBoxAdapter(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SectionTitle(title),
            SizedBox(
              height: 176 + MediaQuery.textScalerOf(context).scale(46),
              child: ListView.separated(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), itemCount: items.length, separatorBuilder: (_, __) => const SizedBox(width: 12), itemBuilder: (_, i) => SizedBox(width: 128, child: _tile(items[i]))),
            ),
          ]),
        );
    return Scaffold(
      appBar: PageHeader(title: 'Spor kültürü', actions: [
        PopupMenuButton<String>(
          tooltip: 'Spora göre seç',
          icon: Icon(_sport.isEmpty ? Icons.tune_rounded : Icons.filter_alt_rounded),
          onSelected: (v) => setState(() => _sport = v),
          itemBuilder: (_) => [const PopupMenuItem(value: '', child: Text('Bütün sporlar')), for (final s in sports) PopupMenuItem(value: s, child: Text(s))],
        ),
      ]),
      body: Column(children: [
        SizedBox(
          height: 52,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [for (final k in _kinds) Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Text(k), selected: k == _kind, labelStyle: TextStyle(color: k == _kind ? Theme.of(context).colorScheme.onPrimary : null), onSelected: (_) => setState(() => _kind = k)))]),
        ),
        Expanded(
          child: list.isEmpty
              ? EmptyNote(text: _kind == 'Listem' ? 'Beğendiğini listene ekle, burada dursun.' : 'Bu seçime uyan bir şey yok.', action: 'Hepsini göster', onAction: () => setState(() {
                    _kind = 'Hepsi';
                    _sport = '';
                  }))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: CustomScrollView(slivers: [
                    if (home) SliverToBoxAdapter(child: _pick(_all[DateTime.now().difference(DateTime(2026)).inDays % _all.length])),
                    if (home && going.isNotEmpty) shelf('Devam ettiklerin', going),
                    if (home && top.isNotEmpty) shelf('Üyelerin en sevdikleri', top.take(10).toList()),
                    if (home) const SliverToBoxAdapter(child: SectionTitle('Hepsi')),
                    if (!home) SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 12), child: Text('${list.length} yapım', style: t.bodyMedium))),
                    grid(list),
                    const SliverToBoxAdapter(child: SizedBox(height: 32)),
                  ]),
                ),
        ),
      ]),
    );
  }

  /// Her gün değişen öneri.
  Widget _pick(CultureItem x) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Material(
          clipBehavior: Clip.antiAlias,
          borderRadius: BorderRadius.circular(22),
          child: InkWell(
            onTap: () => _open(x),
            child: Stack(children: [
              Positioned.fill(child: SportField(x.sport)),
              const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x11000000), Color(0xCC000000)])))),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 76, 18, 18),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Bugünün önerisi', style: TextStyle(color: Palet.cream, fontSize: 15, fontWeight: FontWeight.w600)),
                  Text(x.title, style: display(36, color: Colors.white)),
                  const SizedBox(height: 4),
                  Text(x.summary, style: const TextStyle(color: Colors.white, fontSize: 16, height: 1.35)),
                ]),
              ),
            ]),
          ),
        ),
      );

  Widget _tile(CultureItem x) {
    final t = Theme.of(context).textTheme, s = _stats[x.key], votes = (s?['votes'] as num?)?.toInt() ?? 0;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => _open(x),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Stack(fit: StackFit.expand, children: [
              CulturePoster(x.title, x.sport, x.type),
              if (_saved(x)) const Positioned(right: 8, top: 8, child: Icon(Icons.bookmark_rounded, color: Palet.cream, size: 26, shadows: [Shadow(blurRadius: 8)])),
            ]),
          ),
        ),
        const SizedBox(height: 7),
        Text(x.sport, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.labelMedium),
        Row(children: [
          if (votes > 0) ...[const Icon(Icons.star_rounded, size: 17, color: Color(0xFFC98A12)), const SizedBox(width: 3), Text('${s!['rating']}'.replaceAll('.', ','), style: t.labelMedium), const SizedBox(width: 6)],
          Expanded(child: Text(x.type.toLowerCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall)),
        ]),
      ]),
    );
  }

  Future<void> _open(CultureItem x) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _CulturePage(x: x, s: this)));
    if (mounted) unawaited(_load());
  }

  Future<void> _collect(CultureItem x) async {
    try {
      final c = await pickCollection(context, ref);
      if (c == null) return;
      await ref.read(v23SocialRepositoryProvider).addUniversalCollectionItem(collectionId: '${c['id']}', itemType: 'culture', sourceId: x.key, metadata: {'title': x.title, 'type': x.type, 'sport': x.sport, 'summary': x.summary});
      ref.invalidate(collectionsProvider);
      if (mounted) showMessage(context, '${c['name']} koleksiyonuna eklendi.');
    } catch (_) {
      if (mounted) showMessage(context, 'Koleksiyona eklenemedi. Tekrar dene.');
    }
  }
}

/// Yapımın adından ve sporundan çizilen afiş; hazır afişler kullanılmaz.
class CulturePoster extends StatelessWidget {
  const CulturePoster(this.title, this.sport, this.type, {super.key, this.size = 27});
  final String title, sport, type;
  final double size;
  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        SportField(sport),
        const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment(0, -.4), end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xB8000000)]))),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Align(alignment: Alignment.bottomLeft, child: Text(title, maxLines: 4, overflow: TextOverflow.ellipsis, style: display(size, color: Colors.white, height: 1.02))),
        ),
      ]);
}

class _CulturePage extends StatefulWidget {
  const _CulturePage({required this.x, required this.s});
  final CultureItem x;
  final _CultureState s;
  @override
  State<_CulturePage> createState() => _CulturePageState();
}

class _CulturePageState extends State<_CulturePage> {
  CultureItem get x => widget.x;
  _CultureState get s => widget.s;
  List<Map<String, dynamic>>? _reviews;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await s._c.from('culture_reviews').select('id,user_id,body,created_at').eq('item_key', x.key).order('created_at', ascending: false).limit(50);
      final ids = {for (final v in r) '${v['user_id']}'}.toList();
      final people = {if (ids.isNotEmpty) for (final p in await s._c.from('profiles').select('id,display_name,username,avatar_url').inFilter('id', ids)) '${p['id']}': p};
      if (mounted) setState(() => _reviews = [for (final v in r) {...v, 'who': people['${v['user_id']}']}]);
    } catch (_) {
      if (mounted) setState(() => _reviews = const []);
    }
  }

  Future<void> _write(String old) async {
    final text = await askText(context, title: 'Ne düşünüyorsun?', yes: 'Paylaş', max: 400, initial: old);
    if (text == null || text.trim().length < 2) return;
    final uid = s._c.auth.currentUser!.id;
    try {
      await SanctionGuard(s._c).ensureCanWrite();
      if (old.isNotEmpty) await s._c.from('culture_reviews').delete().eq('user_id', uid).eq('item_key', x.key);
      await s._c.from('culture_reviews').insert({'user_id': uid, 'item_key': x.key, 'body': text.trim()});
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, e is SanctionWriteException ? e.message : 'Yorumun kaydedilemedi. Tekrar dene.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme, row = s._mine[x.key] ?? const {}, uid = s._c.auth.currentUser?.id;
    final status = s._saved(x) ? '${row['status'] ?? 'plan'}' : '', stars = (row['rating'] as num?)?.toInt() ?? 0;
    final stat = s._stats[x.key], votes = (stat?['votes'] as num?)?.toInt() ?? 0, people = (stat?['people'] as num?)?.toInt() ?? 0;
    final book = x.type.contains('Kitap'), reviews = _reviews, mine = reviews?.where((r) => r['user_id'] == uid).firstOrNull;
    final names = {for (final e in _CultureState._status.entries) if (e.key != 'reading' || book || x.type.contains('Manga')) if (e.key != 'watching' || x.type != 'Kitap') e.key: e.value};
    Future<void> save({String? status, int? rating}) async {
      await s._save(x, status: status, rating: rating);
      if (mounted) setState(() {});
    }

    return Scaffold(
      body: ListView(padding: EdgeInsets.zero, children: [
        SizedBox(
          height: 250,
          child: Stack(fit: StackFit.expand, children: [
            CulturePoster(x.title, x.sport, x.type, size: 44),
            SafeArea(child: Align(alignment: Alignment.topLeft, child: IconButton(tooltip: 'Geri', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 22)))),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${x.sport}, ${x.type.toLowerCase()}', style: t.titleSmall),
            if (votes > 0 || people > 0) Padding(padding: const EdgeInsets.only(top: 4), child: Text([if (votes > 0) '5 üzerinden ${'${stat!['rating']}'.replaceAll('.', ',')} ($votes puan)', if (people > 0) '$people üyenin listesinde'].join(', '), style: t.bodyMedium)),
            const SizedBox(height: 12),
            Text(x.details.isEmpty ? x.summary : x.details, style: t.bodyLarge),
            if (x.start.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(x.start, style: t.bodyLarge)),
            const SectionTitle('Listemde', padding: EdgeInsets.fromLTRB(0, 20, 0, 8)),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final e in names.entries) ChoiceChip(label: Text(e.value), selected: e.key == status, labelStyle: TextStyle(color: e.key == status ? Theme.of(context).colorScheme.onPrimary : null), onSelected: (_) => save(status: e.key)),
              if (status.isNotEmpty)
                ActionChip(label: const Text('Çıkar'), onPressed: () async {
                  await s._save(x, saved: false);
                  if (mounted) setState(() {});
                }),
            ]),
            const SectionTitle('Puanın', padding: EdgeInsets.fromLTRB(0, 18, 0, 0)),
            Row(children: [for (var i = 1; i <= 5; i++) IconButton(tooltip: '$i yıldız', onPressed: () => save(rating: i), icon: Icon(i <= stars ? Icons.star_rounded : Icons.star_border_rounded, size: 32, color: i <= stars ? const Color(0xFFC98A12) : null))]),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: () => launchUrl(Uri.https('www.google.com', '/search', {'q': '${x.title} ${book ? 'kitap satın al' : 'nereden izlenir'}'}), mode: LaunchMode.externalApplication), child: Text(book ? 'Kitabı bul' : 'Nerede var?', maxLines: 1))),
              const SizedBox(width: 10),
              Expanded(child: OutlinedButton(onPressed: () => s._collect(x), child: const Text('Koleksiyona', maxLines: 1))),
            ]),
            const SizedBox(height: 10),
            SizedBox(width: double.infinity, child: FilledButton(onPressed: () => context.push('/create', extra: {'payload': {'content': '${x.title} hakkında ne düşünüyorsunuz? #SporKültürü'}}), child: const Text('Akışta konuş'))),
            SectionTitle('Üyeler ne diyor?', padding: const EdgeInsets.fromLTRB(0, 22, 0, 4), action: mine == null ? 'Yorum yaz' : 'Yorumumu düzenle', onAction: () => _write('${mine?['body'] ?? ''}')),
            if (reviews == null) const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())),
            if (reviews != null && reviews.isEmpty) Text('Henüz yorum yok. İlkini sen yaz.', style: t.bodyLarge),
            for (final r in reviews ?? const <Map<String, dynamic>>[])
              Builder(builder: (_) {
                final who = r['who'] as Map?, name = '${who?['display_name'] ?? who?['username'] ?? 'Üye'}';
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Avatar(name: name, url: '${who?['avatar_url'] ?? ''}', size: 40, onTap: () => context.push('/user/${r['user_id']}')),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(name, style: t.titleSmall), Text('${r['body']}', style: t.bodyLarge)])),
                    IconButton(
                      tooltip: r['user_id'] == uid ? 'Yorumumu sil' : 'Şikâyet et',
                      onPressed: () async {
                        if (r['user_id'] != uid) return reportContent(context, target: 'Yorum', type: 'culture_review', id: '${r['id']}', snapshot: {'content': r['body'], 'user_id': r['user_id']});
                        await s._c.from('culture_reviews').delete().eq('id', r['id']);
                        await _load();
                      },
                      icon: Icon(r['user_id'] == uid ? Icons.delete_outline_rounded : Icons.flag_outlined, size: 20),
                    ),
                  ]),
                );
              }),
          ]),
        ),
      ]),
    );
  }
}
