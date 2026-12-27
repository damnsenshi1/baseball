import 'package:flutter/material.dart';

class StoreItemSpec {
  const StoreItemSpec({
    required this.id,
    required this.name,
    required this.type,
    required this.price,
    required this.icon,
    required this.desc,
    this.sport = 'Genel',
    this.rarity = 'Standart',
    this.label = '',
    this.colors = const [Color(0xff172554), Color(0xff3b82f6)],
  });

  final String id;
  final String name;
  final String type;
  final int price;
  final IconData icon;
  final String desc;
  final String sport;
  final String rarity;
  final String label;
  final List<Color> colors;

  bool get isFree => price == 0;
  bool get isEquipable => const {
    'Tema',
    'Takım',
    'Çerçeve',
    'Arka Plan',
    'Takım Logosu',
    'Oyuncu Kartı',
  }.contains(type);
}

const storeCatalog = <StoreItemSpec>[
  StoreItemSpec(id:'night_stand',name:'Gece Tribünü',type:'Tema',price:0,icon:Icons.dark_mode_rounded,desc:'Koyu tribün atmosferi ve mor ışıklar.',colors:[Color(0xff17103b),Color(0xff7c3aed)]),
  StoreItemSpec(id:'stadium_lights',name:'Saha Işıkları',type:'Tema',price:120,icon:Icons.stadium_rounded,desc:'Yeşil saha, güçlü kontrast ve maç gecesi hissi.',colors:[Color(0xff052e2b),Color(0xff10b981)]),
  StoreItemSpec(id:'pulse_bg',name:'Fan Pulse',type:'Arka Plan',price:0,icon:Icons.graphic_eq_rounded,desc:'Profil ve kartlarda enerji dalgası arka planı.',colors:[Color(0xff172554),Color(0xff8b5cf6)]),

  StoreItemSpec(id:'fb_theme',name:'Fenerbahçe Matchday',type:'Takım',price:220,icon:Icons.shield_rounded,desc:'Lacivert-sarı maç günü paketi.',sport:'Futbol',label:'FB',colors:[Color(0xff071a52),Color(0xffffd500)]),
  StoreItemSpec(id:'gs_theme',name:'Galatasaray Matchday',type:'Takım',price:220,icon:Icons.shield_rounded,desc:'Kırmızı-sarı maç günü paketi.',sport:'Futbol',label:'GS',colors:[Color(0xffa90432),Color(0xffffb511)]),
  StoreItemSpec(id:'bjk_theme',name:'Beşiktaş Matchday',type:'Takım',price:220,icon:Icons.shield_rounded,desc:'Siyah-beyaz premium görünüm.',sport:'Futbol',label:'BJK',colors:[Color(0xff0a0a0a),Color(0xff777777)]),

  StoreItemSpec(id:'fb_badge',name:'Lacivert-Sarı Takım Rozeti',type:'Takım Logosu',price:95,icon:Icons.shield_rounded,desc:'Profilinde ve Fan Identity kartında kullanılabilen takım rozeti.',sport:'Futbol',label:'FB',colors:[Color(0xff071a52),Color(0xffffd500)]),
  StoreItemSpec(id:'gs_badge',name:'Kırmızı-Sarı Takım Rozeti',type:'Takım Logosu',price:95,icon:Icons.shield_rounded,desc:'Profilinde ve Fan Identity kartında kullanılabilen takım rozeti.',sport:'Futbol',label:'GS',colors:[Color(0xffa90432),Color(0xffffb511)]),
  StoreItemSpec(id:'bjk_badge',name:'Siyah-Beyaz Takım Rozeti',type:'Takım Logosu',price:95,icon:Icons.shield_rounded,desc:'Profilinde ve Fan Identity kartında kullanılabilen takım rozeti.',sport:'Futbol',label:'BJK',colors:[Color(0xff050505),Color(0xffb8b8b8)]),
  StoreItemSpec(id:'football_badge',name:'Futbol Kulübü Rozeti',type:'Takım Logosu',price:70,icon:Icons.sports_soccer_rounded,desc:'Kulüp bağımsız futbol rozeti. Profil kimliğine spor vurgusu ekler.',sport:'Futbol',label:'FC',colors:[Color(0xff064e3b),Color(0xff22c55e)]),
  StoreItemSpec(id:'basketball_badge',name:'Basketbol Kulübü Rozeti',type:'Takım Logosu',price:70,icon:Icons.sports_basketball_rounded,desc:'Basketbol taraftar kimliğinde kullanılabilen kulüp rozeti.',sport:'Basketbol',label:'BC',colors:[Color(0xff7c2d12),Color(0xfffb923c)]),

  StoreItemSpec(id:'champ_frame',name:'Şampiyon Çerçeve',type:'Çerçeve',price:150,icon:Icons.emoji_events_rounded,desc:'Profil fotoğrafında premium şampiyon halkası.',colors:[Color(0xff3b2f0b),Color(0xffffd166)]),
  StoreItemSpec(id:'fire_frame',name:'Ateş Serisi',type:'Çerçeve',price:100,icon:Icons.local_fire_department_rounded,desc:'Sıcak tonlu premium profil çerçevesi.',colors:[Color(0xff431407),Color(0xffff6b35)]),
  StoreItemSpec(id:'fb_frame',name:'Lacivert-Sarı Çerçeve',type:'Çerçeve',price:135,icon:Icons.circle_outlined,desc:'Takım rozetiyle uyumlu lacivert-sarı profil çerçevesi.',sport:'Futbol',label:'FB',colors:[Color(0xff071a52),Color(0xffffd500)]),
  StoreItemSpec(id:'gs_frame',name:'Kırmızı-Sarı Çerçeve',type:'Çerçeve',price:135,icon:Icons.circle_outlined,desc:'Takım rozetiyle uyumlu kırmızı-sarı profil çerçevesi.',sport:'Futbol',label:'GS',colors:[Color(0xffa90432),Color(0xffffb511)]),
  StoreItemSpec(id:'bjk_frame',name:'Siyah-Beyaz Çerçeve',type:'Çerçeve',price:135,icon:Icons.circle_outlined,desc:'Takım rozetiyle uyumlu siyah-beyaz profil çerçevesi.',sport:'Futbol',label:'BJK',colors:[Color(0xff050505),Color(0xffdddddd)]),
  StoreItemSpec(id:'basket_frame',name:'Potanın Ateşi Çerçevesi',type:'Çerçeve',price:120,icon:Icons.sports_basketball_rounded,desc:'Basketbol profilleri için turuncu-siyah çerçeve.',sport:'Basketbol',label:'BB',colors:[Color(0xff1c1917),Color(0xfff97316)]),

  StoreItemSpec(id:'card_striker_10',name:'Forvet 10',type:'Oyuncu Kartı',price:190,icon:Icons.sports_soccer_rounded,desc:'Hız ve bitiricilik temalı koleksiyon kartı.',sport:'Futbol',rarity:'Epic',label:'10',colors:[Color(0xff3b0764),Color(0xffc026d3)]),
  StoreItemSpec(id:'card_playmaker_8',name:'Oyun Kurucu 8',type:'Oyuncu Kartı',price:160,icon:Icons.sports_soccer_rounded,desc:'Pas vizyonu ve oyun aklı temalı koleksiyon kartı.',sport:'Futbol',rarity:'Rare',label:'8',colors:[Color(0xff172554),Color(0xff38bdf8)]),
  StoreItemSpec(id:'card_keeper_1',name:'Duvar 1',type:'Oyuncu Kartı',price:145,icon:Icons.sports_soccer_rounded,desc:'Refleks ve kurtarış temalı kaleci kartı.',sport:'Futbol',rarity:'Rare',label:'1',colors:[Color(0xff052e16),Color(0xff4ade80)]),
  StoreItemSpec(id:'card_guard_3',name:'Clutch Guard 3',type:'Oyuncu Kartı',price:185,icon:Icons.sports_basketball_rounded,desc:'Son toplarda sorumluluk alan guard koleksiyon kartı.',sport:'Basketbol',rarity:'Epic',label:'3',colors:[Color(0xff431407),Color(0xfffb923c)]),
  StoreItemSpec(id:'card_center_12',name:'Paint Beast 12',type:'Oyuncu Kartı',price:150,icon:Icons.sports_basketball_rounded,desc:'Ribaund ve pota altı gücü temalı pivot kartı.',sport:'Basketbol',rarity:'Rare',label:'12',colors:[Color(0xff111827),Color(0xffa78bfa)]),

  StoreItemSpec(id:'neon_card',name:'Neon Fan Card',type:'Fan Card',price:180,icon:Icons.auto_awesome_rounded,desc:'Fan kartına neon kimlik katmanı.',colors:[Color(0xff0f172a),Color(0xffec4899)]),
  StoreItemSpec(id:'derby_badge',name:'Derbi Rozeti',type:'Rozet',price:90,icon:Icons.military_tech_rounded,desc:'Profil vitrini için koleksiyon rozeti.',colors:[Color(0xff172554),Color(0xff3b82f6)]),
];

StoreItemSpec? storeItemById(String id) {
  for (final item in storeCatalog) {
    if (item.id == id) return item;
  }
  return null;
}
