import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../core/design/bb.dart';
import 'arena_game.dart';
import 'scene/people3d.dart';
import 'scene/scene3d.dart';
import 'scene/stadium3d.dart';

enum KickPhase { aim, run, fly, after, replay }

enum KickEnd { goal, saved, post, wide, wall }

/// Kaleci: ne kadar iyi okur, ne kadar çabuk tepki verir, ne kadar uzanır.
class KeeperSkill {
  const KeeperSkill({required this.read, required this.react, required this.speed, required this.reach, required this.error});

  /// [read] vuruşun yönünü doğru okuma olasılığı, [react] tepki (sn), [speed] m/sn, [reach] en çok uzanma (m), [error] tahmin payı (m).
  final double read, react, speed, reach, error;
  KeeperSkill harder(double k) => KeeperSkill(read: min(.95, read + k * .1), react: react - k * .02, speed: speed + k * .3, reach: reach + k * .1, error: error * (1 - k * .15));
}

/// Tek vuruşun baştan belli yolu; tekrar gösterimi aynı yolu yeniden oynatır.
class KickPath {
  KickPath({required this.from, required this.to, required this.time, this.side = 0, this.depth = 0, this.lean = 0});

  /// Yerdeki topun ortası ve kale çizgisindeki varış.
  final V3 from, to;

  /// Uçuş süresi (sn), falsonun büyüklüğü (m, artı sağ).
  final double time, side;

  /// Kaleyle topun kameraya uzaklık farkının topun uzaklığına oranı. Falso, ekranda
  /// parmağın çizdiği eğriyle aynı görünecek biçimde buna göre dağıtılır.
  final double depth;

  /// Çapraz çekişte kavisin ekranda yatıklığı.
  final double lean;
  static const g = 9.81;

  /// Uçuşun kesildiği an ve sonrasındaki hız.
  double stop = 0;
  V3 after = V3.zero;
  KickEnd end = KickEnd.goal;
  bool caught = false;

  double _bend(double k) {
    if (side == 0) return 0;
    final far = 1 + depth, now = 1 + depth * k, u = k * far / now, c = lean;
    final q = c.abs() < .01 ? u : ((1 + c) - sqrt(max(0, (1 + c) * (1 + c) - 4 * c * u))) / (2 * c);
    return 4 * side * q * (1 - q) * now / far;
  }

  V3 flight(double t) {
    final k = t / time, p = V3.lerp(from, to, k);
    return V3(p.x + _bend(k), max(from.y, p.y + g * time * time / 2 * k * (1 - k)), p.z);
  }

  V3 velocity(double t) => (flight(t) - flight(t - .01)) * 100;
}

/// Kaleye vuruş oyunlarının ortak sahnesi: koşu, vuruş, kaleci, file, tekrar.
abstract class KickGame extends ArenaGame {
  KickGame(super.seed, super.level);

  static const ballR = .11, drawR = .15;
  final scene = Scene(), stadium = Stadium(), goal = Goal();
  final flick = Flick();
  KickPhase phase = KickPhase.aim;
  double t = 0, clock = 0, cheer = 0;
  KickPath? path;
  int shots = 0;

  /// Topun yeri; kaleci ve çember.
  V3 spot = const V3(0, 0, 11);
  double keeperX = 0;
  V3 _hands = V3.zero, _guess = V3.zero;
  double _react = .2;
  V3? target;
  bool hitTarget = false;

  KeeperSkill get skill;
  double get runTime => .62;
  double get zoom => 1.95;
  double get back => 6;

  /// Kaleye bakan yön.
  V3 get toGoal => (const V3(0, 0, 0) - spot).withY(0).unit;
  V3 get right => toGoal.cross(V3.up).unit;

  Camera get aimCamera => Camera(spot - toGoal * back + right * .4 + const V3(0, 2.25, 0), V3.lerp(spot, V3.zero, 1).withY(1.35), zoom: zoom, middle: .4);

  Camera cameraNow() {
    final base = aimCamera;
    if (phase == KickPhase.aim || path == null) return base;
    if (phase == KickPhase.replay) {
      final k = path!, side = k.to.x >= 0 ? -1.0 : 1.0;
      final ball = ballAt(_replayT);
      final near = t / 2.1;
      return Camera(V3(side * (4.6 - near * 1.2), 1.5, 8.6 - near * 2.4), V3.lerp(V3(k.to.x * .5, 1.25, 0), ball, ball.z < 3 ? .25 : .1), zoom: 1.7, middle: .45);
    }
    final far = spot.withY(0).length, end = Camera(base.pos + toGoal * (far * .24) + right * 1.05 - V3.up * .3, V3((path!.to.x).clamp(-3.5, 3.5) * .22, 1.35, 0), zoom: zoom * .94, middle: .4);
    final k = phase == KickPhase.run ? 0.0 : phase == KickPhase.fly ? (t / path!.time).clamp(0.0, 1.0) * .8 : .8 + .2 * min(1, t / .5);
    final e = k * k * (3 - 2 * k);
    final cam = Camera.lerp(base, end, e);
    // Vuruşta ve golde hafif sarsıntı.
    final shake = phase == KickPhase.after && path!.end == KickEnd.goal ? max(0.0, .35 - t) * .12 : 0.0;
    return Camera(cam.pos + V3(sin(clock * 71) * shake, cos(clock * 59) * shake, 0), cam.at, zoom: cam.zoom, middle: cam.middle);
  }

  static const _replayFrom = .3;
  double get _replayT => path == null ? 0 : max(0.0, path!.stop - _replayFrom) + t * .34;

  // ------------------------------------------------------------------ Kontrol

  @override
  void down(Offset p) {
    if (phase == KickPhase.aim && p.dy > size.height * .42) flick.begin(p);
    if (phase == KickPhase.replay) t = 99;
  }

  @override
  void move(Offset p, double time) => flick.add(p, time);

  @override
  void up(Offset p, double time) {
    if (phase != KickPhase.aim || flick.start == null) return;
    flick.add(p, time);
    final plan = _read();
    if (plan == null) return flick.clear();
    shootAt(plan.$1, plan.$2, plan.$3, plan.$4);
  }

  /// Parmağın çizdiği yol: varış yeri, sertlik (0-1) ve falso (m).
  (V3, double, double, double)? _read() {
    final end = flick.last;
    if (end == null || size.isEmpty) return null;
    _lens.begin(_none, size, aimCamera);
    final ball = _lens.project(spot + V3.up * ballR)!, base = _lens.project(V3.zero.withY(ballR))!.dy;
    // Topun gerisine çekip bırakmak vuruşu iptal eder.
    if ((end - flick.start!).distance < 40 || end.dy > ball.dy - 24) return null;
    // Kaleye varan parmak nerede bırakıldıysa top oraya; kısa kalan aynı doğrultuda yerden.
    final aim = end.dy <= base ? end : Offset(ball.dx + (end.dx - ball.dx) * (ball.dy - base) / (ball.dy - end.dy), base);
    final at = _lens.pick(aim, 0), y = at.y <= 2.2 ? at.y : 2.2 + (at.y - 2.2) * .3;
    final to = V3(at.x.clamp(-9, 9).toDouble(), max(ballR, y), 0);
    final power = ((flick.velocity().distance / size.height - .5) / 2.3).clamp(0.0, 1.0);
    // Kavis kale uzaklığındaki metreye çevrilir; top ekranda parmağın çizdiği eğriyi izler.
    final most = spot.length * .3, d = aim - ball, side = flick.bend() * d.distance * d.distance / max(1, d.dy.abs()) / _lens.scaleAt(to);
    final lean = d.dy == 0 ? 0.0 : (4 * flick.bend() * d.dx / d.dy).clamp(-.9, .9).toDouble();
    return (to, power, side.clamp(-most, most).toDouble(), lean);
  }

  final _lens = Scene.lens();
  double timeFor(double power) => (.95 - power * .4) * max(1, spot.length / 11);

  KickPath _route(V3 to, double power, double side, [double lean = 0]) {
    _lens.begin(_none, size.isEmpty ? const Size(360, 760) : size, aimCamera);
    final near = _lens.depth(spot), far = _lens.depth(to);
    return KickPath(from: spot + V3.up * ballR, to: to, time: timeFor(power), side: side, depth: (far - near) / near, lean: lean);
  }

  /// [side] falso (m), artı sağ.
  void shootAt(V3 to, double power, double side, [double lean = 0]) {
    if (phase != KickPhase.aim) return;
    shots++;
    final p = path = _route(to, power, side, lean);
    _plan(p);
    settle(p);
    hitTarget = p.end == KickEnd.goal && target != null && V3(to.x - target!.x, to.y - target!.y, 0).length < .52;
    phase = KickPhase.run;
    t = 0;
    onEvent?.call('kac');
  }

  void _plan(KickPath p) {
    final s = skill, start = V3(keeperX, 1.25, 0), reads = rnd.nextDouble() < s.read;
    double noise() => (rnd.nextDouble() + rnd.nextDouble() - 1) * s.error;
    _react = s.react + rnd.nextDouble() * .05;
    if (reads) {
      _guess = V3(p.to.x + noise() * 1.4, p.to.y + noise(), 0);
    } else {
      final side = rnd.nextDouble() < .2 ? 0.0 : (rnd.nextBool() ? 1.0 : -1.0);
      _guess = V3(keeperX + side * (1.4 + rnd.nextDouble() * 1.4), .4 + rnd.nextDouble() * 1.5, 0);
    }
    _guess = V3(_guess.x.clamp(-3.5, 3.5).toDouble(), _guess.y.clamp(.25, 2.35).toDouble(), 0);
    final d = _guess - start, far = min(d.length, min(s.reach, s.speed * max(0.0, p.time - _react)));
    _hands = start + d.unit * (d.length < .01 ? 0 : far);
  }

  /// Topun nerede ve nasıl durduğunu belirler.
  void settle(KickPath p) {
    p.stop = p.time;
    final v = p.velocity(p.time), x = p.to.x, y = p.to.y;
    final inside = x.abs() < goal.half - ballR && y < goal.height - ballR;
    final post = !inside && x.abs() < goal.half + .17 && y < goal.height + .2;
    if (inside) {
      // Eller ya da uzanan gövde topa değdi mi?
      final hand = V3(x - _hands.x, y - _hands.y, 0).length, start = V3(keeperX, .95, 0);
      final body = _toLine(V3(x, y, 0), start, _hands);
      if (hand < .4 || body < .27) {
        p.end = KickEnd.saved;
        p.caught = hand < .17 && x.abs() < 1.7;
        final away = (x - keeperX).abs() < .15 ? (rnd.nextBool() ? 1.0 : -1.0) : (x - keeperX).sign;
        p.after = V3(away * (2.5 + rnd.nextDouble() * 2), 1.8 + rnd.nextDouble() * 1.6, 4.5 + rnd.nextDouble() * 2);
      } else {
        p.end = KickEnd.goal;
        p.after = V3(v.x * .3, v.y * .25, v.z * .42);
      }
    } else if (post) {
      p.end = KickEnd.post;
      p.after = y > goal.height - ballR ? V3(v.x * .5, 4.2, -v.z * .2) : V3(-x.sign * (1.5 + rnd.nextDouble()), v.y * .4 + 1, -v.z * .42);
    } else {
      p.end = KickEnd.wide;
      p.after = v;
    }
  }

  static double _toLine(V3 p, V3 a, V3 b) {
    final d = b - a, l = d.dot(d), k = l < 1e-6 ? 0.0 : ((p - a).dot(d) / l).clamp(0.0, 1.0);
    return (p - (a + d * k)).length;
  }

  // -------------------------------------------------------------------- Zaman

  int get points => (hitTarget ? 2 : 1) * level;

  /// Sonuç belli olunca puan ve yazı. Kaçırınca false.
  void judge(KickPath p) {
    final good = p.end == KickEnd.goal;
    if (good) {
      score += points;
      cheer = 1;
      goal
        ..hit = V3(p.to.x, p.to.y, -1.2)
        ..swing = 1;
      final top = p.to.y > 1.75 && p.to.x.abs() > 2.5;
      say(hitTarget ? 'Halkadan! +$points' : top ? 'Doksana! +$points' : 'GOL! +$points');
      onEvent?.call('file');
      onEvent?.call('tribun');
      stadium.party(V3(p.to.x * .6, 1.4, -.5), count: hitTarget || top ? 130 : 70);
    } else {
      say(switch (p.end) { KickEnd.saved => p.caught ? 'Kaleci tuttu' : 'Kurtardı!', KickEnd.post => 'Direk!', KickEnd.wall => 'Baraja takıldı', _ => p.to.y >= goal.height ? 'Üstten dışarı' : 'Dışarı' });
      onEvent?.call(p.end == KickEnd.post ? 'direk' : p.end == KickEnd.wide ? 'kac' : 'vurus');
      if (p.end == KickEnd.saved || p.end == KickEnd.post) cheer = .3;
    }
    judged(good);
  }

  void judged(bool good);
  bool get finished;
  void next();

  bool get wantsReplay => path!.end == KickEnd.goal && (hitTarget || path!.side.abs() > 1 || path!.to.y > 1.75 || path!.to.x.abs() > 2.9);

  void ready() {
    phase = KickPhase.aim;
    t = 0;
    path = null;
    hitTarget = false;
    flick.clear();
    next();
  }

  @override
  void step(double dt) {
    clock += dt;
    cheer = max(0, cheer - dt * .45);
    stadium.step(dt);
    goal.step(phase == KickPhase.replay ? dt * .34 : dt);
    t += dt;
    final p = path;
    switch (phase) {
      case KickPhase.aim:
        break;
      case KickPhase.run:
        if (t >= runTime) {
          phase = KickPhase.fly;
          t = 0;
          onEvent?.call('vurus');
        }
      case KickPhase.fly:
        if (t >= p!.stop) {
          phase = KickPhase.after;
          t = 0;
          judge(p);
        }
      case KickPhase.after:
        if (t > (p!.end == KickEnd.goal ? 1.15 : 1.0)) {
          if (wantsReplay) {
            phase = KickPhase.replay;
            t = 0;
            goal.swing = 0;
          } else {
            _close();
          }
        }
      case KickPhase.replay:
        final now = _replayT;
        if (goal.swing == 0 && now >= p!.stop && now < p.stop + .05) goal.swing = 1;
        if (t > 2.1) _close();
    }
  }

  void _close() {
    if (finished) {
      over = true;
    } else {
      ready();
    }
  }

  /// Vuruştan [s] saniye sonra top nerede?
  V3 ballAt(double s) {
    final p = path;
    if (p == null) return spot + V3.up * drawR;
    if (s <= p.stop) return p.flight(s) + V3.up * (drawR - ballR);
    var at = p.flight(p.stop), v = p.after;
    if (p.caught) return at + V3(0, -min(.35, (s - p.stop) * .6), .12);
    const h = 1 / 90;
    for (var k = p.stop; k < s; k += h) {
      v = V3(v.x * .995, v.y - 9.81 * h, v.z * .995);
      at = at + v * h;
      if (at.y < drawR) {
        at = at.withY(drawR);
        v = V3(v.x * .72, v.y.abs() * .5, v.z * .72);
      }
      if (p.end == KickEnd.goal) {
        if (at.z < -1.35) {
          at = V3(at.x, at.y, -1.35);
          v = V3(v.x * .3, v.y, .4);
        }
        if (at.x.abs() > goal.half - .2) at = V3(at.x.sign * (goal.half - .2), at.y, at.z);
        if (at.y > goal.height - .25) at = at.withY(goal.height - .25);
      } else if (at.z < -4.3 && at.y < 1.1) {
        at = V3(at.x, at.y, -4.3);
        v = V3(v.x, v.y, v.z.abs() * .3);
      }
    }
    return at;
  }

  /// Vuruş anına göre süre; vuruştan önce eksi.
  double get now => switch (phase) { KickPhase.aim => -9, KickPhase.run => t - runTime, KickPhase.fly => t, KickPhase.after => path!.stop + t, KickPhase.replay => _replayT };

  // -------------------------------------------------------------------- Çizim

  static const kickerKit = Kit(shirt: 0xFF0B3A6B, shorts: 0xFFF4F4F4, sock: 0xFF0B3A6B, shoe: 0xFFF2B705);
  static const keeperKit = Kit(shirt: 0xFFF2B705, shorts: 0xFF14181F, sock: 0xFFF2B705, shoe: 0xFFF4F4F4, glove: 0xFFFFFFFF, long: true, hair: 0xFF1B1410);

  Pose kickerPose() {
    final d = toGoal, r = right, plant = spot - d * .12 - r * .3, start = spot - d * 2.7 - r * 1.75;
    if (phase == KickPhase.aim) return standing(start, d, clock);
    final s = now;
    if (s < -.12) {
      final k = ((s + runTime) / (runTime - .12)).clamp(0.0, 1.0), at = V3.lerp(start, plant, k);
      return running(at, (plant - start).withY(0).unit, k * 9.4 + .4);
    }
    if (s < .34) {
      // Sağ ayak geriden gelir, topa vurur, öne savrulur.
      final k = ((s + .12) / .46).clamp(0.0, 1.0), a = -1.15 + 2.5 * Curves.easeOut.transform(k);
      final pel = plant + V3(0, .87, 0) + d * (.1 * k);
      return Pose(
        pelvis: pel,
        up: (V3.up - d * (.2 - .34 * k) - r * .12).unit,
        front: d,
        leftHand: pel + V3.up * .52 - r * .5 + d * (.1 + .2 * k),
        rightHand: pel + V3.up * .3 + r * .42 - d * (.1 + .3 * k),
        leftFoot: plant + V3.up * .07,
        rightFoot: pel + r * .16 + d * (sin(a) * .84) - V3.up * (cos(a) * .8),
      );
    }
    final at = plant + d * .25, end = path?.end;
    if (s < (path?.stop ?? 0) + .1 || end == null) return standing(at, d, clock);
    return end == KickEnd.goal ? cheering(at, d, clock) : sulking(at, d, clock);
  }

  Pose keeperPose() {
    const front = V3(0, 0, 1);
    final s = now, bob = phase == KickPhase.aim || s < 0 ? sin(clock * 4.6) : 0.0;
    final x = keeperX + (phase == KickPhase.aim ? sin(clock * 1.7) * .12 : 0);
    final rest = V3(x, .8 + bob.abs() * .03, .35);
    final p = path, k = p == null ? 0.0 : Curves.easeOutCubic.transform(((s - _react) / max(.12, p.time - _react)).clamp(0.0, 1.0));
    final h = p?.end == KickEnd.saved && s >= p!.stop - .05 ? V3(p.to.x, p.to.y, 0) : _hands;
    final hand0 = V3(x, 1.12, .82), hand = V3.lerp(hand0, V3(h.x, h.y, .28), k);
    final dx = h.x - x, lean = dx.sign * max(0.0, dx.abs() - .35).clamp(0, 2.3) / 2.3 * 1.32 * k;
    final body = V3(sin(lean), cos(lean), .2 * (1 - k)).unit;
    var pelvis = V3.lerp(rest, V3.lerp(V3(h.x, h.y, .28) - body * 1.12, rest, dx.abs() < .35 && h.y < 1.3 ? .75 : 0), k);
    pelvis = pelvis.withY(max(.26, pelvis.y));
    final side = const V3(1, 0, 0) * .3;
    V3 foot(double q) {
      final ground0 = V3(x + q * .3, .07, .35), air = pelvis - body * (.78 + q * dx.sign * .06) + V3(q * .16 * cos(lean), 0, .05);
      final f = V3.lerp(ground0, air, k * min(1, lean.abs() * 1.4 + max(0, h.y - 1.9)));
      return f.withY(max(.07, f.y));
    }

    // Kaleci sağa sola bakmaz; topun geldiği yana uzanır, sonra yere düşer.
    final drop = p == null || s < p.stop ? 0.0 : 4.9 * (s - p.stop) * (s - p.stop);
    V3 low(V3 v, double floor) => v.withY(max(floor, v.y - drop * lean.abs().clamp(0, 1)));
    final spread = V3(-body.y, body.x, 0) * .13;
    final a = V3.lerp(hand0 - side, hand + spread, k), b = V3.lerp(hand0 + side, hand - spread, k);
    return Pose(pelvis: low(pelvis, .2), up: drop > 0 && lean != 0 ? V3(body.x, max(.05, body.y - drop * .3), body.z).unit : body, front: front, leftHand: low(b, .1), rightHand: low(a, .1), leftFoot: low(foot(1), .07), rightFoot: low(foot(-1), .07));
  }

  List<(Pose, Kit)> extras() => const [];
  void drawExtras(Scene s) {}
  static final _none = Canvas(ui.PictureRecorder());

  @override
  void draw(Canvas canvas, Size s) {
    size = s;
    scene.begin(canvas, s, cameraNow());
    stadium.draw(scene, clock, cheer);
    drawPitch(scene, near: phase == KickPhase.replay ? null : spot);
    drawBoards(scene, -4.6, -31.2, 31.2);
    final ball = ballAt(max(0, now)), keeper = keeperPose(), kicker = kickerPose(), people = extras();
    final started = now >= 0, close = phase == KickPhase.replay;
    scene.openShadows();
    goal.shadows(scene);
    shadowPerson(scene, keeper);
    if (!close) shadowPerson(scene, kicker);
    for (final (p, _) in people) {
      shadowPerson(scene, p);
    }
    scene.ballShadow(ball, drawR);
    scene.closeShadows();
    goal.drawNet(scene);
    final aim = target;
    if (aim != null && (phase == KickPhase.aim || phase == KickPhase.run || phase == KickPhase.fly)) _ring(canvas, aim);
    drawExtras(scene);
    if (started && now < path!.stop + .25) {
      final list = [for (var i = 14; i >= 0; i--) if (now - i * .018 > 0) ballAt(min(path!.stop, now - i * .018))];
      drawTrail(scene, list, drawR, Palet.cream);
    }
    goal.drawPosts(scene);
    drawPerson(scene, keeper, keeperKit);
    for (final (p, k) in people) {
      drawPerson(scene, p, k);
    }
    if (!close) drawPerson(scene, kicker, kickerKit);
    final spin = started ? Turn.about(V3(1, (-path!.side * .8).clamp(-2, 2), 0), -min(now, path!.stop + 1) * 17) : Turn.none;
    scene.mesh(footballMesh, ball, turn: spin, scale: drawR, shine: .45);
    scene.flush();
    if (!close) drawNumber(scene, kicker, '10', Palet.cream);
    stadium.drawConfetti(scene);
    drawVignette(scene);
    if (close) {
      drawText(canvas, 'TEKRAR', Offset(s.width / 2, s.height * .84), 24, Palet.cream);
      drawText(canvas, 'Geçmek için dokun', Offset(s.width / 2, s.height * .88), 17, Colors.white70);
    }
    if (phase == KickPhase.aim) _guide(canvas);
  }

  void _ring(Canvas canvas, V3 at) {
    final c = scene.project(at);
    if (c == null) return;
    final r = scene.scaleAt(at) * .5 * (1 + .05 * sin(clock * 6));
    canvas.drawCircle(c, r, fill(const Color(0x33F2B705)));
    canvas.drawCircle(c, r, line(const Color(0xFFF2B705), max(2.5, r * .14)));
    drawText(canvas, 'x2', c, max(14, r * .85), const Color(0xFFFFE08A));
  }

  void _guide(Canvas canvas) {
    final list = flick.path.toList();
    if (list.length > 1) {
      final plan = level < 3 ? _read() : null;
      if (plan != null) {
        // Topun gideceği yer; kolayda yolun tamamı da görünür.
        final to = scene.project(plan.$1), route = _route(plan.$1, plan.$2, plan.$3, plan.$4);
        if (level == 1) {
          for (var i = 1; i < 16; i++) {
            final o = scene.project(route.flight(route.time * i / 16));
            if (o != null) canvas.drawCircle(o, 5 - i * .2, fill(const Color(0xCCF2B705)));
          }
        }
        if (to != null) {
          canvas.drawCircle(to, 13, line(const Color(0xFFF2B705), 3));
          canvas.drawCircle(to, 3.5, fill(const Color(0xFFF2B705)));
        }
      }
      for (var i = 1; i < list.length; i++) {
        canvas.drawLine(list[i - 1], list[i], line(Palet.cream.withValues(alpha: .12 + .75 * i / list.length), 3 + 5 * i / list.length));
      }
    } else if (shots == 0 && !cover) {
      final o = scene.project(spot + V3.up * drawR);
      if (o == null) return;
      final k = (clock % 1.4) / 1.4, up = o - Offset(0, 34 + 90 * k);
      canvas.drawLine(o - const Offset(0, 34), up, line(Palet.cream.withValues(alpha: 1 - k), 6));
      canvas.drawCircle(up, 9, fill(Palet.cream.withValues(alpha: 1 - k)));
    }
  }
}
