import 'dart:async';
import 'dart:math';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:flutter/services.dart';

import '../../core/design/bb.dart';

/// Favori takım gol atınca ekranın üstünde beliren kutlama. Dokunuşları engellemez.
class GoalCelebration extends StatefulWidget {
  const GoalCelebration({super.key, required this.team, required this.score, required this.onDone, this.sound = true});
  final String team, score;
  final VoidCallback onDone;
  final bool sound;

  static OverlayEntry? _now;

  /// [message]: "Chelsea gol attı: Coventry City 0–2 Chelsea, 57. dakika"
  static void show(OverlayState overlay, String message, {bool sound = true}) {
    final parts = message.split(' gol attı: ');
    if (parts.length < 2) return;
    _now?.remove();
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => GoalCelebration(
        team: parts.first,
        score: parts.sublist(1).join(),
        sound: sound,
        onDone: () {
          if (_now != entry) return;
          entry.remove();
          _now = null;
        },
      ),
    );
    _now = entry;
    overlay.insert(entry);
  }

  @override
  State<GoalCelebration> createState() => _GoalCelebrationState();
}

class _GoalCelebrationState extends State<GoalCelebration> with SingleTickerProviderStateMixin {
  late final _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 4200));
  AudioPlayer? _player;
  final _bits = [for (var i = 0; i < 90; i++) _Bit(Random())];

  @override
  void initState() {
    super.initState();
    _a.forward().whenComplete(widget.onDone);
    _shake();
    if (widget.sound) _play();
  }

  Future<void> _shake() async {
    for (var i = 0; i < 3; i++) {
      unawaited(HapticFeedback.heavyImpact());
      await Future<void>.delayed(const Duration(milliseconds: 170));
    }
  }

  Future<void> _play() async {
    try {
      final player = _player = AudioPlayer();
      // Bildirim sesi sayılır; telefon sessizdeyse çalmaz, müziği susturmaz.
      await player.setAudioContext(AudioContext(android: const AudioContextAndroid(usageType: AndroidUsageType.notification, contentType: AndroidContentType.sonification, audioFocus: AndroidAudioFocus.gainTransientMayDuck)));
      await player.play(AssetSource('audio/gooool.wav'));
    } catch (_) {
      // Ses çalamasa da kutlama görünür.
    }
  }

  @override
  void dispose() {
    _a.dispose();
    _player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return IgnorePointer(child: SizedBox.expand(child: AnimatedBuilder(animation: _a, builder: (context, _) => _frame(context, _a.value, still))));
  }

  Widget _frame(BuildContext context, double v, bool still) {
    double part(double from, double to, [Curve c = Curves.easeOut]) => c.transform(((v - from) / (to - from)).clamp(0.0, 1.0));
    final size = MediaQuery.sizeOf(context);
    final slide = still ? 0.0 : (1 - part(0, .1, Curves.easeOutCubic)) * -size.width + part(.9, 1, Curves.easeInCubic) * size.width;
    return Opacity(
      opacity: still ? part(0, .05) * (1 - part(.93, 1)) : 1,
      child: Stack(children: [
        Positioned.fill(child: ColoredBox(color: Palet.navy.withValues(alpha: .45 * part(0, .06) * (1 - part(.88, 1))))),
        Align(
          alignment: const Alignment(0, -.25),
          child: Transform.translate(
            offset: Offset(slide, 0),
            child: Transform.rotate(
              angle: -.07,
              child: OverflowBox(
                maxWidth: size.width * 1.3,
                minWidth: size.width * 1.3,
                fit: OverflowBoxFit.deferToChild,
                child: Container(
                  width: size.width * 1.3,
                  padding: EdgeInsets.symmetric(vertical: 22, horizontal: size.width * .15 + 20),
                  decoration: const BoxDecoration(color: Palet.navy, border: Border.symmetric(horizontal: BorderSide(color: Palet.cream, width: 5))),
                  child: MediaQuery.withNoTextScaling(
                    child: DefaultTextStyle(
                      style: const TextStyle(decoration: TextDecoration.none),
                      child: Semantics(
                        liveRegion: true,
                        label: 'Gol! ${widget.team}. ${widget.score}',
                        excludeSemantics: true,
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          FittedBox(
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              for (final (i, ch) in 'GOOOL!'.split('').indexed)
                                Transform.scale(
                                  scale: still ? 1 : part(.07 + i * .035, .2 + i * .035, Curves.elasticOut) * (1 + .05 * sin(v * 40 + i) * (1 - part(.5, .7))),
                                  child: Text(ch, style: display(112, color: ch == 'O' ? Colors.white : Palet.cream, height: 1)),
                                ),
                            ]),
                          ),
                          const SizedBox(height: 8),
                          Opacity(
                            opacity: still ? 1 : part(.3, .4),
                            child: Column(children: [
                              Text(widget.team, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: display(34, color: Colors.white)),
                              const SizedBox(height: 4),
                              Text(widget.score, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(fontFamily: 'Barlow', fontSize: 18, fontWeight: FontWeight.w600, color: Palet.cream, decoration: TextDecoration.none)),
                            ]),
                          ),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (!still) Positioned.fill(child: CustomPaint(painter: _Confetti(_bits, v))),
      ]),
    );
  }
}

class _Bit {
  _Bit(Random r)
      : x = r.nextDouble(),
        start = r.nextDouble() * .35,
        speed = .8 + r.nextDouble() * .7,
        sway = r.nextDouble() * 6.28,
        size = 7 + r.nextDouble() * 7,
        color = const [Palet.cream, Colors.white, Palet.red, Color(0xFF6FA8DC)][r.nextInt(4)];
  final double x, start, speed, sway, size;
  final Color color;
}

class _Confetti extends CustomPainter {
  const _Confetti(this.bits, this.v);
  final List<_Bit> bits;
  final double v;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (final b in bits) {
      final t = (v - .06 - b.start) * b.speed * 1.7;
      if (t < 0 || t > 1.1) continue;
      canvas.save();
      canvas.translate(b.x * size.width + sin(t * 9 + b.sway) * 22, t * (size.height + 40) - 20);
      canvas.rotate(t * 10 + b.sway);
      canvas.scale(1, cos(t * 14 + b.sway));
      canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: b.size, height: b.size * .55), paint..color = b.color.withValues(alpha: (1 - ((v - .85) / .15).clamp(0, 1)).toDouble()));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_Confetti old) => old.v != v;
}
