import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as markdown;
import 'package:provider/provider.dart';

import '../../state/app_state.dart';
import '../../utils/link_favicon.dart';

class ExternalLinkIconBuilder extends MarkdownElementBuilder {
  @override
  Widget? visitElementAfterWithContext(
    BuildContext context,
    markdown.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    final href = element.attributes['href'];
    if (href == null) return null;
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Text.rich(
      TextSpan(
        children: [
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.only(right: 3),
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: () => context.read<AppState>().openLink(href),
                  child: Tooltip(
                    message: href,
                    child: ExternalLinkFavicon(url: href, color: color),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ExternalLinkFavicon extends StatelessWidget {
  final String url;
  final Color color;
  final double size;

  const ExternalLinkFavicon({
    super.key,
    required this.url,
    required this.color,
    this.size = 14,
  });

  @override
  Widget build(BuildContext context) {
    final faviconUrl = faviconUrlForOrigin(url);
    final fallback = Icon(Icons.public, size: size, color: color);
    if (faviconUrl == null) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: Image.network(
        faviconUrl,
        width: size,
        height: size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}
