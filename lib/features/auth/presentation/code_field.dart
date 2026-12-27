import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/design/bb.dart';

/// E-postayla gelen kodun yazıldığı alan ve yeniden isteme düğmesi.
class CodeField extends StatefulWidget {
  const CodeField({super.key, required this.controller, required this.onResend, this.error, this.onSubmitted, this.enabled = true});
  final TextEditingController controller;
  final Future<void> Function() onResend;
  final String? error;
  final VoidCallback? onSubmitted;
  final bool enabled;
  @override
  State<CodeField> createState() => _CodeFieldState();
}

class _CodeFieldState extends State<CodeField> {
  static const _pause = 60;
  int _left = _pause;
  late Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_left > 0) setState(() => _left--);
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  Future<void> _resend() async {
    setState(() => _left = _pause);
    await widget.onResend();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          controller: widget.controller,
          enabled: widget.enabled,
          autofocus: true,
          keyboardType: TextInputType.number,
          autofillHints: const [AutofillHints.oneTimeCode],
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
          textAlign: TextAlign.center,
          textInputAction: widget.onSubmitted == null ? TextInputAction.next : TextInputAction.done,
          onSubmitted: widget.onSubmitted == null ? null : (_) => widget.onSubmitted!(),
          style: display(34, color: Theme.of(context).colorScheme.onSurface).copyWith(letterSpacing: 8),
          decoration: InputDecoration(labelText: 'E-postana gelen kod', errorText: widget.error, errorMaxLines: 3),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(onPressed: _left > 0 || !widget.enabled ? null : _resend, child: Text(_left > 0 ? 'Yeni kod iste ($_left sn)' : 'Yeni kod iste')),
        ),
      ]);
}
