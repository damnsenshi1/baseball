import 'package:flutter/material.dart';

/// Official BASEBALL wordmark used across splash/header surfaces.
class BaseballWordmark extends StatelessWidget {
  const BaseballWordmark({
    super.key,
    this.height = 44,
    this.color,
    this.fit = BoxFit.contain,
  });

  final double height;
  final Color? color;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/branding/baseball_wordmark.png',
      height: height,
      fit: fit,
      filterQuality: FilterQuality.high,
      color: color,
      colorBlendMode: color == null ? null : BlendMode.srcIn,
      semanticLabel: 'BASEBALL',
    );
  }
}
