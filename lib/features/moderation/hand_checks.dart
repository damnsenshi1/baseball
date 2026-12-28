import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/app_update/app_update_service.dart';
import '../../core/session/user_prefs.dart';

typedef HandCheck = ({String id, String title, String how, String route});

/// Telefonda elle bakılacak özellikler. Her yeni özellik buraya eklenir.
const handChecks = <HandCheck>[
  (id: 'video', title: 'Kısa videolar', how: 'Alttaki çizgiyi sürükle, üstten sesi kapat, basılı tutunca hızlansın, dokununca dursun.', route: '/reels'),
  (id: 'video_paylas', title: 'Video paylaşma', how: 'Dikey bir video paylaş. Kapağı kırpılmadan görünmeli, bir iki saniyede başlamalı.', route: '/reels/create'),
  (id: 'gonderi', title: 'Gönderi düzenleme', how: 'Kendi gönderinde üç noktaya dokun: fotoğraf ekle, kaldır, sırala.', route: 'profilim'),
  (id: 'yorum', title: 'Yorumları kapatma', how: 'Kendi gönderinde üç noktadan yorumları kapat; başka hesap yazamamalı.', route: 'profilim'),
  (id: 'begeni', title: 'Beğeni sayısını gizleme', how: 'Üç noktadan gizle; sen görürsün, başka hesap görmez.', route: 'profilim'),
  (id: 'magaza', title: 'Mağaza', how: 'Bir ürünü üzerinde dene, satın al, profilinde görünsün. Puan lazımsa Yönetim, Mağaza sekmesinden ekle.', route: '/store'),
  (id: 'gorev', title: 'Görevler', how: 'Biten görevin puanını al; ikinci kez verilmemeli.', route: '/missions'),
  (id: 'topluluk', title: 'Topluluk akışı', how: 'Topluluğunda fotoğraf paylaş, anket aç, bir paylaşımı üste sabitle, kapak seç.', route: '/communities'),
  (id: 'etkinlik', title: 'Topluluk etkinliği', how: 'İki kişilik etkinlik aç; üyelere bildirim gitsin, kadro dolunca üçüncü kişi alınmasın.', route: '/communities'),
  (id: 'takim', title: 'Takım seçme ve takım sayfası', how: 'Logolardan takımını seç. Tut düğmesi takımını seçer; logoya dokununca maçları, sırası ve taraftarları gelmeli.', route: '/favorites'),
  (id: 'kultur', title: 'Spor kültürü', how: 'Bir yapıma puan ver, yorum yaz, listene ekle. Yönetim, Kültür sekmesinden yeni yapım ekle.', route: '/sport-culture'),
  (id: 'oyun', title: 'Oyunlar', how: 'Frikik, penaltı, kaleci, basket ve beyzbolu kolay ve zorda dene: takılmadan aksın, top parmağını bıraktığın yere ve çizdiğin kavisle gitsin, ses gelsin, skor sıralamaya yazılsın.', route: '/game'),
  (id: 'reklam', title: 'Reklam', how: 'Plus’ın varsa önce geri al. Yönetim, Gelir sekmesinde Deneme reklamı göster düğmesine bas; ana sayfada, videolarda ve oyunlarda çıkmalı.', route: '/home'),
  (id: 'plus', title: 'Plus sayfası', how: 'Gelir sekmesinden Birine Plus hediye et, Kendime seç. Profilinde rozet çıkmalı, Mağaza’da Kuyruklu Yıldız açılmalı, reklamlar kaybolmalı.', route: '/plus'),
  (id: 'kamera', title: 'Hikâye kamerası', how: 'Fotoğraf ve video çek, galeriden seç, yazı ve çizim ekle.', route: '/story/create'),
  (id: 'sarki', title: 'Hikâyeye şarkı', how: 'Bir şarkı ekle: düzenlerken çalmalı. Üstüne dokun: başlangıcı değişmeli, şarkı değişmeli ya da kalkmalı. Paylaşınca hikâyede de çalmalı.', route: '/story/create'),
  (id: 'cikar', title: 'Takipçiyi çıkarma', how: 'Seni takip eden birinin profilinde Takiptesin düğmesine ya da üç noktaya dokun, takipçilerinden çıkar. Takipçi sayın azalmalı.', route: '/people'),
  (id: 'halka', title: 'Hikâye halkası', how: 'Hikâye paylaştıktan sonra akıştaki, profildeki ve mesajlardaki profil resminde halka görünmeli; dokununca hikâye açılmalı.', route: '/home'),
  (id: 'sarki_gonderi', title: 'Gönderi ve videoda şarkı', how: 'Fotoğraf ve kısa video paylaşırken şarkı ekle; akışta ses açıkken çalmalı.', route: '/create'),
  (id: 'izin', title: 'Fotoğraf izni', how: 'Fotoğraflar satırına dokun; izin penceresi ya da telefon ayarı açılmalı.', route: '/settings/permissions'),
  (id: 'guvenlik', title: 'Hesap güvenliği', how: 'İki adımlı giriş, açık oturumlar ve e-posta değiştirme.', route: '/settings/security'),
];

/// Kurucunun elle işaretlediği liste. Sonuçlar telefonda durur, rapora eklenir.
class HandCheckList extends StatefulWidget {
  const HandCheckList({super.key});

  static String get _key => 'elle_deneme_${AppBuildInfo.build}';

  static Future<Map<String, bool>> read() async {
    try {
      final raw = await UserPrefs.getString(_key);
      return raw == null ? {} : Map<String, bool>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return {};
    }
  }

  static Future<List<String>> report() async {
    final m = await read();
    return [for (final x in handChecks) '[${m[x.id] == null ? 'BAKILMADI' : m[x.id]! ? 'ÇALIŞIYOR' : 'SORUN VAR'}] ${x.title}'];
  }

  @override
  State<HandCheckList> createState() => _HandCheckListState();
}

class _HandCheckListState extends State<HandCheckList> {
  Map<String, bool> _marks = {};

  @override
  void initState() {
    super.initState();
    HandCheckList.read().then((m) => mounted ? setState(() => _marks = m) : null);
  }

  void _mark(String id, bool v) {
    setState(() => _marks[id] == v ? _marks.remove(id) : _marks[id] = v);
    UserPrefs.setString(HandCheckList._key, jsonEncode(_marks));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme, c = Theme.of(context).colorScheme;
    final ok = _marks.values.where((x) => x).length, bad = _marks.length - ok;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Telefonda dene ve işaretle', style: t.titleLarge),
      Text('${handChecks.length} özellikten $ok tanesi çalışıyor${bad == 0 ? '' : ', $bad tanesinde sorun var'}. Aç, dene, geri gelip işaretle.', style: t.bodyMedium),
      for (final x in handChecks) ...[
        const SizedBox(height: 12),
        InkWell(
          onTap: () => context.push(x.route == 'profilim' ? '/user/${UserPrefs.currentUserId}' : x.route),
          child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(x.title, style: t.titleMedium), Text(x.how, style: t.bodyMedium?.copyWith(color: c.onSurfaceVariant))])),
            const Icon(Icons.chevron_right_rounded),
          ]),
        ),
        const SizedBox(height: 6),
        Wrap(spacing: 8, children: [
          ChoiceChip(label: const Text('Çalışıyor'), selected: _marks[x.id] == true, labelStyle: TextStyle(color: _marks[x.id] == true ? c.onPrimary : null), onSelected: (_) => _mark(x.id, true)),
          ChoiceChip(label: const Text('Sorun var'), selected: _marks[x.id] == false, selectedColor: c.error, labelStyle: TextStyle(color: _marks[x.id] == false ? c.onError : null), onSelected: (_) => _mark(x.id, false)),
        ]),
        const SizedBox(height: 10),
        const Divider(),
      ],
    ]);
  }
}
