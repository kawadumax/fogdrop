import 'package:flutter/material.dart';

class FogComposerSubmit extends StatelessWidget {
  const FogComposerSubmit({
    super.key,
    required this.label,
    required this.buttonKey,
    required this.posting,
    required this.onPressed,
  });

  final String label;
  final Key buttonKey;
  final bool posting;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ElevatedButton(
      key: buttonKey,
      onPressed: onPressed,
      style: ElevatedButton.styleFrom(
        backgroundColor: colors.primary,
        foregroundColor: colors.onPrimary,
        disabledBackgroundColor: colors.surfaceContainerHighest,
        disabledForegroundColor: colors.onSurfaceVariant,
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: posting
          ? SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(
                color: colors.primary,
                strokeWidth: 2,
              ),
            )
          : Text(label),
    );
  }
}
