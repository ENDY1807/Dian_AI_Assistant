import 'package:flutter/material.dart';

import '../network/connectivity_service.dart';
import '../theme/jarvis_theme.dart';

/// Futuristic container card with subtle cyan border and optional low-RAM mode.
class JarvisCard extends StatelessWidget {
  const JarvisCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.borderColor,
    this.enableGlow = false,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? borderColor;
  final bool enableGlow;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: BorderSide(
        color: borderColor ?? JarvisColors.border,
        width: 1,
      ),
    );

    final inner = Padding(
      padding: padding,
      child: child,
    );

    final material = Material(
      color: JarvisColors.surfaceElevated,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: onTap == null
          ? inner
          : InkWell(
              onTap: onTap,
              child: inner,
            ),
    );

    if (!enableGlow) return material;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: JarvisColors.cyan.withValues(alpha: 0.14),
            blurRadius: 14,
            spreadRadius: 1,
          ),
        ],
      ),
      child: material,
    );
  }
}

/// Compact pill badge showing real-time module status.
class StatusBadge extends StatelessWidget {
  const StatusBadge({
    super.key,
    required this.health,
    this.customLabel,
  });

  final ConnectionHealth health;
  final String? customLabel;

  @override
  Widget build(BuildContext context) {
    final (Color color, String label) = switch (health) {
      ConnectionHealth.online => (JarvisColors.online, customLabel ?? 'ONLINE'),
      ConnectionHealth.offline =>
        (JarvisColors.offline, customLabel ?? 'OFFLINE'),
      ConnectionHealth.unconfigured =>
        (JarvisColors.unconfigured, customLabel ?? 'NOT SET'),
      ConnectionHealth.error => (JarvisColors.warning, customLabel ?? 'ERROR'),
      ConnectionHealth.checking =>
        (JarvisColors.cyan, customLabel ?? 'CHECKING'),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
          ),
        ],
      ),
    );
  }
}

/// Minimalist geometric DIAN AI emblem backed by generated asset logo.
class JarvisLogo extends StatelessWidget {
  const JarvisLogo({super.key, this.size = 40, this.showGlow = true});

  final double size;
  final bool showGlow;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: JarvisColors.surface,
        border: Border.all(color: JarvisColors.cyan, width: 1.5),
        boxShadow: showGlow
            ? [
                BoxShadow(
                  color: JarvisColors.cyan.withValues(alpha: 0.28),
                  blurRadius: 12,
                ),
              ]
            : null,
      ),
      child: ClipOval(
        child: Image.asset(
          'assets/images/dian_logo.png',
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => Center(
            child: Container(
              width: size * 0.45,
              height: size * 0.45,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: JarvisColors.electricBlue, width: 2),
                color: JarvisColors.cyan.withValues(alpha: 0.2),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Honest module placeholder for phases not yet implemented (no fake data/buttons).
class ModulePhaseNotice extends StatelessWidget {
  const ModulePhaseNotice({
    super.key,
    required this.icon,
    required this.title,
    required this.phaseLabel,
    required this.description,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String phaseLabel;
  final String description;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: JarvisCard(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 48, color: JarvisColors.cyan),
                const SizedBox(height: 14),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: JarvisColors.electricBlue.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    phaseLabel,
                    style: const TextStyle(
                      color: JarvisColors.cyan,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: JarvisColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  description,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 14,
                    height: 1.45,
                    color: JarvisColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: onAction,
                  icon: const Icon(Icons.tune),
                  label: Text(actionLabel),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
