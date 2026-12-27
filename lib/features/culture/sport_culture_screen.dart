import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/design/bb.dart';
import '../../core/social/collection_picker.dart';
import '../v23/v23_social_repository.dart';

class _CultureItem {
  const _CultureItem(this.key,this.title,this.type,this.sport,this.summary,this.start,this.details,{this.tags=const[]});
  final String key,title,type,sport,summary,start,details;
  final List<String> tags;
}

const _cultureCatalog=< _CultureItem>[
  _CultureItem('blue-lock','Blue Lock','Anime, Manga','Futbol','Ego, rekabet ve golcü psikolojisini yüksek tempoda işler.','Anime ile başla; devam etmek istersen mangaya geç.','Takım oyunundan çok bireysel gelişim ve golcü zihniyetini merkeze alır. Futbol taktiğini karakter rekabetiyle harmanlayan hızlı bir giriş.',tags:['anime','forvet','Japonya']),
  _CultureItem('ao-ashi','Ao Ashi','Anime, Manga','Futbol','Taktik, saha görüşü ve altyapı gelişimi.','Daha gerçekçi futbol gelişimi arıyorsan iyi başlangıç.','Altyapı futbolu, pozisyon bilgisi ve oyun görüşüne daha gerçekçi yaklaşır. Blue Lock sonrası farklı bir futbol tonu isteyenlere iyi gider.',tags:['anime','taktik','altyapı']),
  _CultureItem('captain-tsubasa','Captain Tsubasa','Anime, Manga','Futbol','Spor anime tarihinin en ikonik futbol serilerinden.','Klasiklere meraklıysan anime/mangadan başlayabilirsin.','Futbol sevgisi, rekabet ve büyük hedefler üzerine kurulu klasik bir spor serisidir.',tags:['klasik','anime']),
  _CultureItem('haikyuu','Haikyuu!!','Anime, Manga','Voleybol','Takım oyunu, gelişim ve güçlü maç temposu.','Anime başlangıç için çok erişilebilir.','Pozisyonlar, iletişim ve çalışma disiplinini eğlenceli biçimde anlatır. Voleybola yeni merak salanlar için güçlü giriş kapısı.',tags:['anime','takım']),
  _CultureItem('slam-dunk','Slam Dunk','Anime, Manga','Basketbol','Klasik lise basketbolu ve karakter gelişimi.','Klasik spor hikâyesi arıyorsan buradan başla.','Basketbol sevgisinin oluşmasını, takım olmayı ve rekabeti daha gerçekçi bir tonda işler.',tags:['anime','klasik']),
  _CultureItem('kuroko','Kuroko no Basket','Anime, Manga','Basketbol','Stilize yetenekler ve yüksek tempolu rekabet.','Gösterişli maçlar istiyorsan uygun.','Gerçekçilikten ziyade tempo ve karakter yetenekleri ön plandadır.',tags:['anime','rekabet']),
  _CultureItem('hajime','Hajime no Ippo','Anime, Manga','Dövüş sporları','Boks tekniği, disiplin ve uzun karakter yolculuğu.','Uzun soluklu seri isteyenlere.','Antrenman, teknik gelişim ve ring psikolojisini güçlü karakter hikâyeleriyle birleştirir.',tags:['boks','anime']),
  _CultureItem('megalo-box','Megalo Box','Anime','Dövüş sporları','Retro-fütüristik boks atmosferi ve sıradan birinin yükseliş hikâyesi.','Kısa ve sert bir seri isteyenlere.','Boksu stilize bir dünyada, kimlik ve sınıf temalarıyla işler.',tags:['boks','anime']),
  _CultureItem('initial-d','Initial D','Anime, Manga','Motor sporları','Touge yarışları, sürüş tekniği ve otomobil kültürü.','Otomobil kültürü seviyorsan direkt gir.','Japon otomobil kültürü, sürüş çizgisi ve mekanik merakını dramatik yarışlarla harmanlar.',tags:['otomobil','anime']),
  _CultureItem('yowamushi','Yowamushi Pedal','Anime, Manga','Bisiklet','Yol bisikleti, takım rolleri ve dayanıklılık.','Bisiklet sporuna eğlenceli giriş için.','Uzun etapların takım dinamiklerini ve yarış psikolojisini anlatır.',tags:['bisiklet','anime']),
  _CultureItem('major','Major','Anime, Manga','Beyzbol','Çocukluktan profesyonelliğe uzanan beyzbol yolculuğu.','Uzun karakter gelişimi seviyorsan.','Beyzbol kurallarını karakter gelişimiyle birlikte öğrenmek isteyenler için güçlü seçenek.',tags:['beyzbol','anime']),
  _CultureItem('one-outs','One Outs','Anime, Manga','Beyzbol','Beyzbol, psikolojik oyunlar ve strateji.','Daha yetişkin ve zihin oyunu ağırlıklı seri arıyorsan.','Saha içi stratejiyi pazarlık, psikoloji ve risk yönetimiyle birleştirir.',tags:['beyzbol','strateji']),
  _CultureItem('eyeshield21','Eyeshield 21','Anime, Manga','Amerikan futbolu','Hız, takım rolleri ve Amerikan futboluna eğlenceli giriş.','Kuralları serinin içinde öğrenmek isteyenlere.','Pozisyonları ve oyunun temel dinamiklerini anime temposuyla tanıtır.',tags:['nfl','anime']),
  _CultureItem('ping-pong','Ping Pong the Animation','Anime','Masa tenisi','Yetenek, motivasyon ve kimlik üzerine kısa ama yoğun bir seri.','Kısa ve karakter odaklı bir spor işi isteyenlere.','Spor başarısının psikolojik tarafını farklı görsel diliyle işler.',tags:['anime','psikoloji']),
  _CultureItem('free','Free!','Anime','Yüzme','Takım bağı, rekabet ve yüzme kültürü.','Karakter ilişkisi ağırlıklı spor anime isteyenlere.','Yüzmeyi takım ve bireysel hedefler üzerinden anlatır.',tags:['yüzme','anime']),
  _CultureItem('yuri-ice','Yuri!!! on Ice','Anime','Buz pateni','Performans baskısı ve artistik buz pateni dünyası.','Kısa ve karakter merkezli seri arıyorsan.','Sahne performansı, koç-sporcu ilişkisi ve rekabeti işler.',tags:['buz pateni','anime']),
  _CultureItem('fever-pitch','Fever Pitch','Kitap','Futbol','Taraftarlık kültürünü kişisel bir hikâyeyle anlatır.','Tribün kültürüne meraklıysan oku.','Futbolun sadece 90 dakika değil, gündelik hayat ve kimlik üzerindeki etkisini anlamak için iyi bir başlangıç.',tags:['kitap','taraftar']),
  _CultureItem('inverting-pyramid','Inverting the Pyramid','Kitap','Futbol','Futbol taktiklerinin tarihsel gelişimi.','Taktik tarihine meraklıysan.','Dizilişlerin ve futbol düşüncesinin nasıl evrildiğini tarihsel bağlamla inceler.',tags:['kitap','taktik']),
  _CultureItem('moneyball','Moneyball','Film, Kitap','Beyzbol','Veriyle takım kurma ve geleneksel oyuncu izleme çatışması.','İstatistik seviyorsan buradan başla.','Spor yönetiminde veri kullanımını erişilebilir biçimde anlatır; beyzbol bilmeyenlere de hitap eder.',tags:['film','veri']),
  _CultureItem('last-dance','The Last Dance','Belgesel','Basketbol','Jordan dönemi Bulls ve elit rekabet psikolojisi.','NBA tarihine girmek için güçlü seçim.','Takım içi gerilim, liderlik ve 90’lar NBA atmosferini birlikte sunar.',tags:['belgesel','NBA']),
  _CultureItem('senna','Senna','Belgesel','Motor sporları','Ayrton Senna’nın kariyeri ve Formula 1 rekabeti.','F1 tarihine meraklıysan izle.','Sporcu karakteri, güvenlik tartışmaları ve pist üstü rekabet üzerinden önemli bir dönemi anlatır.',tags:['F1','belgesel']),
  _CultureItem('drive-survive','Formula 1: Drive to Survive','Belgesel, Dizi','Motor sporları','F1 paddock dünyasını ve sezon rekabetini dramatik anlatımla sunar.','Modern F1’e yeni giriyorsan erişilebilir başlangıç.','Takımlar, pilotlar ve sezon içi gerilimleri takip etmeyi kolaylaştırır.',tags:['F1','dizi']),
  _CultureItem('friday-night','Friday Night Lights','Dizi','Amerikan futbolu','Takım, kasaba kültürü ve genç sporcuların baskısı.','Karakter odaklı spor dizisi arayanlara.','Saha dışındaki hayatı spor kadar önemseyen uzun soluklu takım hikâyesidir.',tags:['dizi','amerikan futbolu']),
  _CultureItem('free-solo','Free Solo','Belgesel','Doğa sporları','Risk, hazırlık ve zihinsel dayanıklılık.','Spor psikolojisi meraklılarına.','Performansın fiziksel tarafı kadar odak, korku yönetimi ve hazırlık sürecini merkeze alır.',tags:['belgesel','doğa']),
  _CultureItem('creed','Creed','Film','Dövüş sporları','Boks mirası, antrenman ve yeni nesil bir sporcu hikâyesi.','Dram + boks filmi isteyenlere.','Klasik boks filmi formülünü modern karakter hikâyesiyle birleştirir.',tags:['film','boks']),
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
  Map<String, Map<String, dynamic>> _mine = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final uid = _c.auth.currentUser?.id;
    if (uid == null) return;
    try {
      final rows = await _c.from('culture_user_state').select('item_key,saved,status,rating').eq('user_id', uid);
      if (mounted) setState(() => _mine = {for (final r in rows) '${r['item_key']}': r});
    } catch (_) {
      if (mounted) showMessage(context, 'Listen yüklenemedi.', action: 'Tekrar dene', onAction: _load);
    }
  }

  bool _saved(_CultureItem x) => _mine[x.key]?['saved'] == true;

  Future<bool> _save(_CultureItem x, {bool saved = true, String? status, int? rating}) async {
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
    final sports = {for (final x in _cultureCatalog) x.sport};
    final list = [for (final x in _cultureCatalog) if ((_kind == 'Hepsi' || (_kind == 'Listem' ? _saved(x) : x.type.contains(_kind))) && (_sport.isEmpty || x.sport == _sport)) x];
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
          height: 48,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [for (final k in _kinds) Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Text(k), selected: k == _kind, onSelected: (_) => setState(() => _kind = k)))]),
        ),
        Expanded(
          child: list.isEmpty
              ? EmptyNote(text: _kind == 'Listem' ? 'Beğendiğini listene ekle, burada dursun.' : 'Bu seçime uyan bir şey yok.', action: 'Hepsini göster', onAction: () => setState(() => (_kind = 'Hepsi', _sport = '')))
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 24),
                  itemCount: list.length,
                  itemBuilder: (_, i) {
                    final x = list[i], saved = _saved(x);
                    return ListTile(
                      title: Text(x.title),
                      subtitle: Text('${x.sport}, ${x.type.toLowerCase()}\n${x.summary}'),
                      isThreeLine: true,
                      trailing: IconButton(tooltip: saved ? 'Listemden çıkar' : 'Listeme ekle', onPressed: () => _save(x, saved: !saved), icon: Icon(saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded)),
                      onTap: () => _open(x),
                    );
                  },
                ),
        ),
      ]),
    );
  }

  Future<void> _open(_CultureItem x) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (sheet) => StatefulBuilder(builder: (sheet, redraw) {
          final t = Theme.of(sheet).textTheme, row = _mine[x.key] ?? const {};
          final status = _saved(x) ? '${row['status'] ?? 'plan'}' : '', stars = (row['rating'] as num?)?.toInt() ?? 0;
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(x.title, style: display(34)),
                Text('${x.sport}, ${x.type.toLowerCase()}', style: t.bodyMedium),
                const SizedBox(height: 14),
                Text(x.details, style: t.bodyLarge),
                const SizedBox(height: 8),
                Text(x.start, style: t.bodyLarge),
                const SectionTitle('Listemde', padding: EdgeInsets.fromLTRB(0, 20, 0, 8)),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final s in _status.entries)
                    ChoiceChip(
                      label: Text(s.value),
                      selected: s.key == status,
                      onSelected: (_) async {
                        await _save(x, status: s.key);
                        if (sheet.mounted) redraw(() {});
                      },
                    ),
                ]),
                const SectionTitle('Puanın', padding: EdgeInsets.fromLTRB(0, 18, 0, 0)),
                Row(children: [
                  for (var i = 1; i <= 5; i++)
                    IconButton(
                      tooltip: '$i yıldız',
                      onPressed: () async {
                        await _save(x, rating: i);
                        if (sheet.mounted) redraw(() {});
                      },
                      icon: Icon(i <= stars ? Icons.star_rounded : Icons.star_border_rounded, size: 30),
                    ),
                ]),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () {
                      Navigator.pop(sheet);
                      context.push('/create', extra: {
                        'payload': {'content': '${x.title} hakkında ne düşünüyorsunuz? #SporKültürü'},
                      });
                    },
                    child: const Text('Bunu paylaş'),
                  ),
                ),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: OutlinedButton(onPressed: () => launchUrl(Uri.https('www.google.com', '/search', {'q': '${x.title} ${x.type.contains('Kitap') ? 'kitap satın al' : 'nereden izlenir'}'}), mode: LaunchMode.externalApplication), child: Text(x.type.contains('Kitap') ? 'Kitabı bul' : 'Nerede var?', maxLines: 1))),
                  const SizedBox(width: 10),
                  Expanded(child: OutlinedButton(onPressed: () => _collect(x), child: const Text('Koleksiyona', maxLines: 1))),
                ]),
              ]),
            ),
          );
        }),
      );

  Future<void> _collect(_CultureItem x) async {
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
