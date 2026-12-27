import 'package:flutter/material.dart';

class BaseballPasswordField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final ValueChanged<String>? onChanged;
  final String? errorText;
  final String? helperText;
  final String? autofillHint;
  final FocusNode? focusNode;
  final TextInputAction? textInputAction;
  final void Function(String)? onFieldSubmitted;

  const BaseballPasswordField({
    super.key,
    required this.controller,
    required this.label,
    this.onChanged,
    this.errorText,
    this.helperText,
    this.autofillHint,
    this.focusNode,
    this.textInputAction,
    this.onFieldSubmitted,
  });

  @override
  State<BaseballPasswordField> createState() => _BaseballPasswordFieldState();
}

class _BaseballPasswordFieldState extends State<BaseballPasswordField> {
  bool _obscure = true;

  void _toggle() => setState(() => _obscure = !_obscure);

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: widget.controller,
      obscureText: _obscure,
      keyboardType: TextInputType.visiblePassword,
      autofillHints: widget.autofillHint != null
          ? [widget.autofillHint!]
          : null,
      focusNode: widget.focusNode,
      textInputAction: widget.textInputAction,
      onSubmitted: widget.onFieldSubmitted,
      onChanged: widget.onChanged,
      decoration: InputDecoration(
        labelText: widget.label,
        helperText: widget.helperText,
        errorText: widget.errorText,
        prefixIcon: const Icon(Icons.lock_outline),
        suffixIcon: IconButton(
          icon: Icon(_obscure ? Icons.visibility_off : Icons.visibility),
          onPressed: _toggle,
        ),
      ),
    );
  }
}
