import 'package:flutter/material.dart';
import '../helpers/auth_validators.dart';

class PasswordStrengthIndicator extends StatelessWidget {
  final PasswordStrength strength;

  const PasswordStrengthIndicator({super.key, required this.strength});

  double get value {
    switch (strength) {
      case PasswordStrength.veryWeak:
        return 0.2;
      case PasswordStrength.weak:
        return 0.4;
      case PasswordStrength.medium:
        return 0.6;
      case PasswordStrength.strong:
        return 0.8;
      case PasswordStrength.veryStrong:
        return 1.0;
    }
  }

  String get label {
    switch (strength) {
      case PasswordStrength.veryWeak:
        return 'Çok Zayıf';
      case PasswordStrength.weak:
        return 'Zayıf';
      case PasswordStrength.medium:
        return 'Orta';
      case PasswordStrength.strong:
        return 'Güçlü';
      case PasswordStrength.veryStrong:
        return 'Çok Güçlü';
    }
  }

  Color get color {
    switch (strength) {
      case PasswordStrength.veryWeak:
        return Colors.redAccent;
      case PasswordStrength.weak:
        return Colors.deepOrange;
      case PasswordStrength.medium:
        return Colors.amber;
      case PasswordStrength.strong:
        return Colors.lightGreen;
      case PasswordStrength.veryStrong:
        return Colors.green;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LinearProgressIndicator(
          value: value,
          color: color,
          backgroundColor: color.withAlpha((0.2 * 255).round()),
          minHeight: 6,
        ),
        const SizedBox(height: 8),
        Text(
          label,
          style: TextStyle(fontWeight: FontWeight.w600, color: color),
        ),
      ],
    );
  }
}
