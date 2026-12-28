import 'dart:math';

import 'package:flutter/painting.dart';

import '../arena_game.dart' show drawText;
import 'scene3d.dart';

/// Forma ve görünüş.
class Kit {
  const Kit({this.shirt = 0xFF00264C, this.shorts = 0xFF00264C, this.sock = 0xFFFDECCD, this.shoe = 0xFFF4F4F4, this.skin = 0xFFD9A074, this.hair = 0xFF2A1A10, this.glove, this.cap, this.long = false, this.trousers = false});
  final int shirt, shorts, sock, shoe, skin, hair;
  final int? glove, cap;

  /// Uzun kol, uzun pantolon.
  final bool long, trousers;
}

/// Bir anın iskeleti. Dirsek ve dizler el ve ayakların yerinden bulunur.
class Pose {
  Pose({required this.pelvis, this.up = V3.up, required this.front, required V3 leftHand, required V3 rightHand, required V3 leftFoot, required V3 rightFoot, this.nod = 0}) {
    right = front.cross(up).unit;
    neck = pelvis + up * .56;
    head = neck + (up + front * nod).unit * .21;
    shoulder = [neck - right * .19 - up * .05, neck + right * .19 - up * .05];
    hip = [pelvis - right * .1, pelvis + right * .1];
    hand = [_reach(shoulder[0], leftHand, .59), _reach(shoulder[1], rightHand, .59)];
    foot = [_reach(hip[0], leftFoot, .885), _reach(hip[1], rightFoot, .885)];
    elbow = [_joint(shoulder[0], hand[0], .3, .3, front * -.6 - right * .9 - up * .5), _joint(shoulder[1], hand[1], .3, .3, front * -.6 + right * .9 - up * .5)];
    knee = [_joint(hip[0], foot[0], .45, .45, front - right * .15), _joint(hip[1], foot[1], .45, .45, front + right * .15)];
  }
  final V3 pelvis, up, front;
  final double nod;
  late final V3 right, neck, head;
  late final List<V3> shoulder, elbow, hand, hip, knee, foot;

  static V3 _reach(V3 from, V3 to, double most) {
    final d = to - from;
    return d.length <= most ? to : from + d.unit * most;
  }

  static V3 _joint(V3 a, V3 c, double l1, double l2, V3 pole) {
    final d = c - a, l = d.length.clamp(.05, l1 + l2 - .002), u = d.unit;
    final k = (l1 * l1 - l2 * l2 + l * l) / (2 * l), h = sqrt(max(0, l1 * l1 - k * k));
    return a + u * k + (pole - u * pole.dot(u)).unit * h;
  }
}

void drawPerson(Scene s, Pose p, Kit k, {String number = ''}) {
  final up = p.up, side = p.right;
  s.limb(p.pelvis + up * .1, p.neck - up * .08, .15, .195, k.shirt, side: side, ta: .105, tb: .115, bias: .06);
  s.limb(p.pelvis - up * .03, p.pelvis + up * .07, .155, .152, k.shorts, side: side, ta: .115, tb: .108);
  s.limb(p.neck - up * .04, p.neck + up * .07, .055, .05, k.skin);
  s.limb(p.head - up * .025, p.head + up * .035, .098, .108, k.skin);
  final cap = k.cap;
  s.limb(p.head + up * .05 - p.front * .022, p.head + up * .062 - p.front * .012, .112, .11, cap ?? k.hair, bias: .03);
  if (cap != null) s.limb(p.head + up * .05 + p.front * .09, p.head + up * .045 + p.front * .17, .075, .06, cap, side: side, ta: .014, tb: .012, bias: .03);
  for (var i = 0; i < 2; i++) {
    final h = p.hip[i], kn = p.knee[i], f = p.foot[i], cut = V3.lerp(h, kn, k.trousers ? 1 : .62);
    s.limb(h, cut, .092, k.trousers ? .068 : .086, k.shorts);
    if (!k.trousers) s.limb(cut, kn, .07, .057, k.skin);
    final shin = (f - kn).unit, toe = (p.front - shin * p.front.dot(shin)).unit;
    s.limb(kn, f, k.trousers ? .066 : .06, k.trousers ? .058 : .043, k.trousers ? k.shorts : k.sock);
    s.limb(f + shin * .03, f + shin * .045 + toe * .15, .05, .042, k.shoe);
    final sh = p.shoulder[i], el = p.elbow[i], ha = p.hand[i], sleeve = V3.lerp(sh, el, k.long ? 1 : .72);
    s.limb(sh, sleeve, .062, .054, k.shirt);
    if (!k.long) s.limb(sleeve, el, .046, .042, k.skin);
    s.limb(el, ha, k.long ? .05 : .042, k.long ? .042 : .034, k.long ? k.shirt : k.skin);
    final g = k.glove;
    final fore = (ha - el).unit;
    s.limb(ha, ha + fore * (g == null ? .05 : .09), g == null ? .042 : .072, g == null ? .036 : .078, g ?? k.skin, bias: .02);
  }
}

/// Sırttaki numara; kişi çizildikten sonra.
void drawNumber(Scene s, Pose p, String number, Color color) {
  final back = p.pelvis + p.up * .36 - p.front * .122;
  if ((s.camera.pos - back).dot(p.front) > 0) return;
  s.onPlane(back, p.right * .01, p.up * -.01, (c) => drawText(c, number, Offset.zero, 26, color));
}

void shadowPerson(Scene s, Pose p) {
  s.shadow(p.pelvis, p.neck, .17);
  s.shadow(p.head, p.head, .11);
  for (var i = 0; i < 2; i++) {
    s.shadow(p.hip[i], p.knee[i], .08);
    s.shadow(p.knee[i], p.foot[i], .06);
    s.shadow(p.shoulder[i], p.elbow[i], .055);
    s.shadow(p.elbow[i], p.hand[i], .05);
  }
}

/// Ayakta bekleyen kişi.
Pose standing(V3 at, V3 front, double clock, {double spread = .13, double breathe = 1}) {
  final r = front.cross(V3.up).unit, b = sin(clock * 2.1) * .008 * breathe, pel = at + V3(0, .91 + b, 0);
  return Pose(pelvis: pel, front: front, leftHand: pel - r * .27 + V3.up * -.02 + front * .06, rightHand: pel + r * .27 + V3.up * -.02 + front * .06, leftFoot: at - r * spread + V3.up * .07, rightFoot: at + r * spread + V3.up * .07);
}

/// Koşan kişi; [phase] adım açısı, [pace] 0-1.
Pose running(V3 at, V3 front, double phase, {double pace = 1}) {
  final r = front.cross(V3.up).unit, sn = sin(phase), cs = cos(phase);
  final pel = at + V3(0, .88 + .035 * cs.abs() * pace, 0);
  V3 foot(double s, double c, double w) => at + r * w + front * (s * .42 * pace) + V3.up * (.08 + max(0.0, c) * .34 * pace);
  V3 hand(double s, double w) => pel + V3.up * (.2 + .12 * s.abs() * pace) + r * w + front * (s * .32 * pace + .06);
  return Pose(pelvis: pel, up: (V3.up + front * (.16 * pace)).unit, front: front, leftHand: hand(-sn, -.25), rightHand: hand(sn, .25), leftFoot: foot(sn, cs, -.09), rightFoot: foot(-sn, -cs, .09));
}

/// Sevinen kişi.
Pose cheering(V3 at, V3 front, double clock) {
  final r = front.cross(V3.up).unit, j = max(0.0, sin(clock * 7)) * .3, pel = at + V3(0, .9 + j, 0);
  return Pose(pelvis: pel, front: front, leftHand: pel + V3.up * 1.05 - r * .34, rightHand: pel + V3.up * 1.05 + r * .34, leftFoot: at - r * .16 + V3.up * (.07 + j), rightFoot: at + r * .16 + V3.up * (.07 + j * .8), nod: -.25);
}

/// Üzülen kişi: eller başta.
Pose sulking(V3 at, V3 front, double clock) {
  final r = front.cross(V3.up).unit, pel = at + V3(0, .89, 0), head = pel + V3.up * .74;
  return Pose(pelvis: pel, up: (V3.up + front * .06).unit, front: front, leftHand: head - r * .12, rightHand: head + r * .12, leftFoot: at - r * .16 + V3.up * .07, rightFoot: at + r * .16 + V3.up * .07, nod: .3);
}
