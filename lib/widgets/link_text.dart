import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../engine.dart';
import '../theme/design.dart';
import '../theme/icons.dart';
import 'common.dart';
import 'expressive.dart';

enum LinkKind { url, phone, email, upi }

/// A tappable part of a message.
class LinkMatch {
  const LinkMatch(this.start, this.end, this.text, this.kind);
  final int start, end;
  final String text;
  final LinkKind kind;
}

/// Finds links, phone numbers, email addresses and UPI IDs in SMS text.
class Linkifier {
  Linkifier._();

  /// With a scheme or www, or a bare domain ending in a common top-level domain ("i.airtel.in/x").
  static final _url = RegExp(
    r'(?:https?://|www\.)[^\s<>"]+'
    // The label before the ending needs a letter, so "Rs.0.35.to" isn't a link.
    r'|\b(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.)*[a-z0-9-]*[a-z][a-z0-9-]*\.'
    r'(?:com|in|co|org|net|io|me|ly|bz|gl|gd|app|info|ai|cc|to|link|page|xyz|shop|bank|gov|edu|us|uk|biz|live|site|online|club)'
    r'\b(?:/[^\s<>"]*)?',
    caseSensitive: false,
  );
  static final _email = RegExp(r'\b[\w.+-]+@[a-z0-9-]+(?:\.[a-z0-9-]+)*\.[a-z]{2,}\b', caseSensitive: false);

  /// name@bank with no dot after the handle (a dot makes it an email address).
  static final _upi = RegExp(r'\b[\w.-]{2,}@[a-z]{2,}\b(?![.\w@])', caseSensitive: false);

  /// Indian mobile numbers (+91 optional) and 1800/1860 toll-free numbers, not part of longer digit runs.
  static final _phone = RegExp(
    r'(?<![\w+])(?:(?:\+91|0091|91)[\s-]?)?[6-9]\d{4}[\s-]?\d{5}(?![\w])|(?<![\w])18[06]0[\s-]?\d{3}[\s-]?\d{3,4}(?![\w])',
  );

  static List<LinkMatch> find(String text) {
    final out = <LinkMatch>[];
    bool free(int s, int e) => out.every((m) => e <= m.start || s >= m.end);
    void add(RegExp re, LinkKind kind) {
      for (final m in re.allMatches(text)) {
        var s = m.start, e = m.end;
        // Sentence punctuation after a link isn't part of it.
        while (e > s && '.,;:!?)]\'"'.contains(text[e - 1])) {
          e--;
        }
        if (e - s < 4 || !free(s, e)) continue;
        out.add(LinkMatch(s, e, text.substring(s, e), kind));
      }
    }

    // Emails first, so their domain isn't taken as a link.
    add(_email, LinkKind.email);
    add(_url, LinkKind.url);
    add(_upi, LinkKind.upi);
    add(_phone, LinkKind.phone);
    out.sort((a, b) => a.start.compareTo(b.start));
    return out;
  }
}

/// Message text with tappable links, phone numbers, email addresses and UPI IDs.
/// Long-presses still reach the message bubble (only taps are handled here).
class LinkText extends StatefulWidget {
  const LinkText(this.text, {super.key, this.style, this.linkColor});
  final String text;
  final TextStyle? style;
  final Color? linkColor;

  @override
  State<LinkText> createState() => _LinkTextState();
}

class _LinkTextState extends State<LinkText> {
  final List<TapGestureRecognizer> _recognizers = [];
  late List<LinkMatch> _links = Linkifier.find(widget.text);

  @override
  void didUpdateWidget(LinkText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _links = Linkifier.find(widget.text);
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  Widget build(BuildContext context) {
    if (_links.isEmpty) return Text(widget.text, style: widget.style);
    _disposeRecognizers();
    final linkStyle = widget.style?.copyWith(
      color: widget.linkColor,
      decoration: TextDecoration.underline,
      decorationColor: widget.linkColor,
    );
    final spans = <InlineSpan>[];
    var at = 0;
    for (final l in _links) {
      if (l.start > at) spans.add(TextSpan(text: widget.text.substring(at, l.start)));
      final r = TapGestureRecognizer()..onTap = () => openLink(context, l);
      _recognizers.add(r);
      spans.add(TextSpan(text: l.text, style: linkStyle, recognizer: r));
      at = l.end;
    }
    if (at < widget.text.length) spans.add(TextSpan(text: widget.text.substring(at)));
    return Text.rich(TextSpan(style: widget.style, children: spans));
  }
}

/// What a tap on a link does:
/// - web link: a sheet showing the real address (the domain in bold) before opening it, since
///   SMS links are a common phishing route;
/// - phone number: opens the dialer with it (nothing is called until you press call);
/// - email: opens the mail app;
/// - UPI ID: copies it, ready to paste in a UPI app.
void openLink(BuildContext context, LinkMatch l) {
  HapticFeedback.selectionClick();
  switch (l.kind) {
    case LinkKind.phone:
      Engine.call('dial', {'number': l.text.replaceAll(RegExp(r'[\s-]'), '')});
    case LinkKind.email:
      Engine.call('openUrl', {'url': 'mailto:${l.text}'});
    case LinkKind.upi:
      Engine.call('copy', {'text': l.text});
      showToast(context, 'UPI ID copied', subtitle: l.text);
    case LinkKind.url:
      _linkSheet(context, l.text);
  }
}

void _linkSheet(BuildContext context, String raw) {
  final url = raw.contains('://') ? raw : 'https://$raw';
  final host = Uri.tryParse(url)?.host ?? raw;
  showModalBottomSheet<void>(
    sheetAnimationStyle: sheetMotion(context),
    context: context,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Open link?', style: ctx.text.titleLarge),
            const SizedBox(height: 4),
            Text(
              'Check the website before you open it.',
              style: ctx.text.bodyMedium?.copyWith(color: ctx.textSecondary),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: ctx.colors.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(AppDesign.buttonRadius),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(host, style: ctx.text.titleMedium),
                  const SizedBox(height: 4),
                  Text(
                    raw,
                    style: ctx.text.bodySmall?.copyWith(color: ctx.textSecondary),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      Engine.call('copy', {'text': url});
                      showToast(context, 'Link copied');
                    },
                    icon: HeroIcon(AppIcons.copy, size: 18),
                    label: const Text('Copy'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      Engine.call('openUrl', {'url': url});
                    },
                    child: const Text('Open'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
