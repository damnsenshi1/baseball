import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sport_hub/features/shop/shop_art.dart';

const cerceveler = ['streak_frame', 'fb_frame', 'gs_frame', 'bjk_frame', 'bordo_frame', 'yesil_frame', 'dikis_frame', 'basket_frame', 'pist_frame', 'fire_frame', 'neon_frame', 'yildirim_frame', 'champ_frame', 'tac_frame', 'gece_kosusu_frame'];
const kapaklar = ['pulse_bg', 'stadium_lights', 'fb_theme', 'gs_theme', 'bjk_theme', 'bordo_theme', 'elmas_theme', 'parke_theme', 'kort_theme', 'mac_gecesi_theme', 'gun_batimi_theme', 'konfeti_theme'];
const rozetler = ['football_badge', 'basketball_badge', 'beyzbol_badge', 'voleybol_badge', 'fb_badge', 'gs_badge', 'bjk_badge', 'bordo_badge', 'derby_badge', 'alev_badge', 'yildiz_badge', 'kupa_badge'];
const kartlar = ['card_keeper_1', 'card_center_12', 'card_playmaker_8', 'card_guard_3', 'card_striker_10', 'neon_card', 'altin_card'];

void main() {
  testWidgets('mağazadaki her ürünün kendi çizimi var', (t) async {
    // Sunucudaki katalogla birebir aynı olmalı.
    final sql = File('supabase/migrations/20261228110000_ekonomi_magaza.sql').readAsStringSync();
    final kodlar = RegExp(r"^  (?:values )?\('(\w+)','(\w+)'", multiLine: true).allMatches(sql).map((m) => (m[1]!, m[2]!)).toList();
    expect(kodlar.length, 46);
    for (final (k, yuva) in kodlar) {
      expect(switch (yuva) { 'cerceve' => FramedAvatar.has(k), 'kapak' => CoverArt.has(k), 'rozet' => BadgeArt.has(k), _ => CardArt.has(k) }, isTrue, reason: k);
    }
    expect(kodlar.map((x) => x.$1).toSet(), {...cerceveler, ...kapaklar, ...rozetler, ...kartlar});

    t.view.physicalSize = const Size(1500, 1560);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final key = GlobalKey();
    await t.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      home: RepaintBoundary(
        key: key,
        child: Material(
          child: ListView(children: [
            Wrap(children: [for (final k in cerceveler) FramedAvatar(frame: k, size: 136, child: const ColoredBox(color: Color(0xFFDCE6F0), child: SizedBox.square(dimension: 60)))]),
            Wrap(children: [for (final k in kapaklar) Padding(padding: const EdgeInsets.all(5), child: SizedBox(width: 365, height: 160, child: CoverArt(k)))]),
            Wrap(children: [for (final k in rozetler) Padding(padding: const EdgeInsets.all(7), child: BadgeArt(k, size: 110))]),
            Wrap(children: [for (final k in kartlar) Padding(padding: const EdgeInsets.all(6), child: SizedBox(width: 200, height: 280, child: CardArt(k)))]),
          ]),
        ),
      ),
    ));
    await t.pump(const Duration(milliseconds: 700));
    expect(t.takeException(), isNull);
    final yol = Platform.environment['EKRAN_KLASORU'];
    if (yol != null) {
      await t.runAsync(() async {
        final i = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
        File('$yol/vitrin.png').writeAsBytesSync((await i.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
      });
    }
    await t.pumpWidget(const SizedBox());
  });
}
