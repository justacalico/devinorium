import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../models/provider.dart';

/// The logo shown for a provider (CLI) in the model selector and settings.
///
/// The bundled assets under `assets/providers/` are the official brand marks
/// downloaded from each vendor (Devin ships a light variant for dark themes).
/// Unknown providers fall back to a generic icon so new providers render
/// without a code change.
class ProviderIcon extends StatelessWidget {
  final String providerId;
  final String? driver;
  final String? icon;
  final String? accentColor;
  final double size;

  /// Tints the monochrome marks and the fallback icon. Full-color logos
  /// (Devin, OpenCode) ignore it and always render in their brand colors.
  final Color? color;

  /// Optional accessibility label for the icon. Not visible.
  final String? semanticLabel;

  const ProviderIcon({
    super.key,
    required this.providerId,
    this.driver,
    this.icon,
    this.accentColor,
    this.size = 18,
    this.color,
    this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    final accent = parseProviderAccentColor(accentColor);
    final effectiveColor =
        color ?? accent ?? Theme.of(context).colorScheme.onSurface;
    final effectiveDriver = driver ?? legacyProviderDriver(providerId);
    final iconKey = icon?.trim() ?? '';
    final logoKey = iconKey.isEmpty ? effectiveDriver : iconKey;
    final logo = switch (logoKey) {
      'devin' => Image.asset(
        Theme.of(context).brightness == Brightness.dark
            ? 'assets/providers/devin_light.png'
            : 'assets/providers/devin.png',
        width: size,
        height: size,
      ),
      'opencode' => ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.22),
        child: SvgPicture.asset(
          'assets/providers/opencode.svg',
          width: size,
          height: size,
        ),
      ),
      'codex' => SvgPicture.asset(
        'assets/providers/codex.svg',
        width: size,
        height: size,
        colorFilter: ColorFilter.mode(effectiveColor, BlendMode.srcIn),
      ),
      'grok' => SvgPicture.asset(
        'assets/providers/grok.svg',
        width: size,
        height: size,
        colorFilter: ColorFilter.mode(effectiveColor, BlendMode.srcIn),
      ),
      'gemini' => SvgPicture.asset(
        'assets/providers/gemini.svg',
        width: size,
        height: size,
      ),
      'agy' => Image.asset(
        'assets/providers/agy.png',
        width: size,
        height: size,
      ),
      'robot' => Icon(
        Icons.smart_toy_outlined,
        size: size,
        color: effectiveColor,
      ),
      'terminal' => Icon(Icons.terminal, size: size, color: effectiveColor),
      'code' => Icon(Icons.code, size: size, color: effectiveColor),
      'bolt' => Icon(Icons.bolt_outlined, size: size, color: effectiveColor),
      'cloud' => Icon(Icons.cloud_outlined, size: size, color: effectiveColor),
      _ => Icon(Icons.smart_toy_outlined, size: size, color: effectiveColor),
    };

    return semanticLabel == null
        ? logo
        : Semantics(label: semanticLabel, child: logo);
  }
}

/// The human-readable provider name for a known provider id. Unknown ids
/// fall back to the id itself so callers always have a non-empty label.
String providerName(String providerId) =>
    switch (legacyProviderDriver(providerId)) {
      'devin' => 'Devin CLI',
      'opencode' => 'OpenCode',
      'codex' => 'Codex CLI',
      'grok' => 'Grok Code',
      'gemini' => 'Gemini CLI',
      'agy' => 'Antigravity CLI',
      _ => providerId,
    };

String providerDisplayName(List<ProviderInfo> providers, String providerId) {
  for (final provider in providers) {
    if (provider.id == providerId) return provider.displayName;
  }
  return providerName(providerId);
}

String? providerDriverFor(List<ProviderInfo> providers, String providerId) {
  for (final provider in providers) {
    if (provider.id == providerId) return provider.driver;
  }
  return null;
}

Color? parseProviderAccentColor(String? raw) {
  final value = raw?.trim().replaceFirst('#', '') ?? '';
  if (value.length != 6) return null;
  final rgb = int.tryParse(value, radix: 16);
  if (rgb == null) return null;
  return Color(0xff000000 | rgb);
}

ProviderInfo? providerInfoFor(List<ProviderInfo> providers, String providerId) {
  for (final provider in providers) {
    if (provider.id == providerId) return provider;
  }
  return null;
}
