import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Üstteki saat ve pil simgeleri arka plana göre açık ya da koyu olur.
SystemUiOverlayStyle systemBars(Brightness background) =>
    (background == Brightness.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
        .copyWith(statusBarColor: const Color(0x00000000));
