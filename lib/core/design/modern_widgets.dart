import 'package:flutter/material.dart';

import 'tokens.dart';

/// Modern kart: yumuşak gölge, standart radius, opsiyonel glassmorphism.
class ModernCard extends StatelessWidget {
  const ModernCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(AppTokens.s16),
    this.glass = false,
    this.gradient,
    this.borderRadius,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final bool glass;
  final Gradient? gradient;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = borderRadius ?? AppTokens.brLg;
    Widget content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: glass
            ? scheme.surface.withValues(alpha: 0.55)
            : scheme.surfaceContainerLow,
        gradient: gradient,
        borderRadius: radius,
        border: Border.all(
          color: glass
              ? scheme.primary.withValues(alpha: 0.18)
              : scheme.outlineVariant.withValues(alpha: 0.34),
        ),
        boxShadow: AppTokens.shadowSoft(context),
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );
    // Glass görünümü GPU maliyetli BackdropFilter kullanmadan koruyoruz.
    // Feed/reels/story gibi sık rebuild olan ekranlarda bu ciddi akıcılık kazandırır.
    if (glass) {
      content = ClipRRect(borderRadius: radius, child: content);
    }
    if (onTap == null) return content;
    return InkWell(borderRadius: radius, onTap: onTap, child: content);
  }
}

/// Glassmorphism konteyner.
class GlassContainer extends StatelessWidget {
  const GlassContainer({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppTokens.s16),
    this.borderRadius,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) =>
      ModernCard(glass: true, padding: padding, borderRadius: borderRadius, child: child);
}

enum ModernButtonVariant { filled, tonal, outlined, gradient }

/// Modern buton: dolgulu, tonal, çizgili veya gradient varyantları.
class ModernButton extends StatelessWidget {
  const ModernButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.variant = ModernButtonVariant.filled,
    this.expanded = false,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final ModernButtonVariant variant;
  final bool expanded;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final child = loading
        ? const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18),
                const SizedBox(width: AppTokens.s8),
              ],
              Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
            ],
          );

    Widget button = switch (variant) {
      ModernButtonVariant.filled =>
        FilledButton(onPressed: loading ? null : onPressed, child: child),
      ModernButtonVariant.tonal =>
        FilledButton.tonal(onPressed: loading ? null : onPressed, child: child),
      ModernButtonVariant.outlined =>
        OutlinedButton(onPressed: loading ? null : onPressed, child: child),
      ModernButtonVariant.gradient => DecoratedBox(
          decoration: BoxDecoration(
            gradient: AppTokens.primaryGradient(scheme),
            borderRadius: AppTokens.brMd,
          ),
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.transparent,
              shadowColor: Colors.transparent,
              foregroundColor: Colors.white,
            ),
            onPressed: loading ? null : onPressed,
            child: child,
          ),
        ),
    };
    if (expanded) button = SizedBox(width: double.infinity, child: button);
    return button;
  }
}

/// Modern giriş alanı.
class ModernInput extends StatelessWidget {
  const ModernInput({
    super.key,
    this.controller,
    this.label,
    this.hint,
    this.icon,
    this.obscure = false,
    this.maxLines = 1,
    this.keyboardType,
    this.onChanged,
    this.validator,
    this.suffix,
  });

  final TextEditingController? controller;
  final String? label;
  final String? hint;
  final IconData? icon;
  final bool obscure;
  final int maxLines;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onChanged;
  final String? Function(String?)? validator;
  final Widget? suffix;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      obscureText: obscure,
      maxLines: maxLines,
      keyboardType: keyboardType,
      onChanged: onChanged,
      validator: validator,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: icon != null ? Icon(icon) : null,
        suffixIcon: suffix,
      ),
    );
  }
}

/// Modern dialog.
Future<T?> showModernDialog<T>(
  BuildContext context, {
  required String title,
  String? message,
  Widget? content,
  String confirmLabel = 'Tamam',
  String? cancelLabel,
  bool destructive = false,
}) {
  final scheme = Theme.of(context).colorScheme;
  return showDialog<T>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: AppTokens.brLg),
      title: Text(title),
      content: content ?? (message != null ? Text(message) : null),
      actions: [
        if (cancelLabel != null)
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(cancelLabel),
          ),
        FilledButton(
          style: destructive
              ? FilledButton.styleFrom(backgroundColor: scheme.error)
              : null,
          onPressed: () => Navigator.of(ctx).pop(true as T?),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
}

/// Modern bottom sheet.
Future<T?> showModernBottomSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool scrollable = false,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: scrollable,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppTokens.radiusXl)),
    ),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: AppTokens.s16,
          right: AppTokens.s16,
          bottom: MediaQuery.of(ctx).viewInsets.bottom + AppTokens.s16,
        ),
        child: builder(ctx),
      ),
    ),
  );
}
