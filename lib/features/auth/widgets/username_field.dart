import 'package:flutter/material.dart';

class UsernameField extends StatelessWidget {
  final TextEditingController controller;
  final String? errorText;
  final bool isChecking;
  final bool available;
  final String? statusText;
  final Color? statusColor;
  final ValueChanged<String>? onChanged;
  final FocusNode? focusNode;
  final TextInputAction? textInputAction;
  final void Function(String)? onFieldSubmitted;

  const UsernameField({
    super.key,
    required this.controller,
    this.errorText,
    this.isChecking = false,
    this.available = false,
    this.statusText,
    this.statusColor,
    this.onChanged,
    this.focusNode,
    this.textInputAction,
    this.onFieldSubmitted,
  });

  @override
  Widget build(BuildContext context) {
    Widget? suffix;
    if (isChecking) {
      suffix = const SizedBox(
        width: 24,
        height: 24,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    } else if (controller.text.isNotEmpty) {
      suffix = Icon(
        available ? Icons.check_circle_outline : Icons.error_outline,
        color: available ? Colors.green : Colors.red,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: controller,
          keyboardType: TextInputType.text,
          textInputAction: textInputAction,
          focusNode: focusNode,
          onChanged: onChanged,
          onSubmitted: onFieldSubmitted,
          decoration: InputDecoration(
            labelText: 'Kullanıcı adı',
            hintText: 'Örn: furkan_23',
            prefixIcon: const Icon(Icons.person_outline),
            suffixIcon: suffix,
            errorText: errorText,
          ),
        ),
        if (statusText != null) ...[
          const SizedBox(height: 8),
          Text(
            statusText!,
            style: TextStyle(color: statusColor ?? Colors.grey, fontSize: 13),
          ),
        ],
      ],
    );
  }
}
