import 'package:flutter/material.dart';
import 'package:notes_core/notes_core.dart';

import '../theme.dart';

/// Adresses web écrites telles quelles dans le texte (sans [texte](lien)).
final kBareUrl = RegExp(r'''(?:https?://|www\.)[^\s<>"'`]+''', caseSensitive: false);

/// Fin d'adresse à ignorer : ponctuation de fin de phrase, parenthèse fermante
/// non ouverte dans l'adresse.
String _trimUrl(String u) {
  var s = u;
  while (s.isNotEmpty) {
    final last = s[s.length - 1];
    if ('.,;:!?»'.contains(last)) {
      s = s.substring(0, s.length - 1);
    } else if (last == ')' && '('.allMatches(s).length < ')'.allMatches(s).length) {
      s = s.substring(0, s.length - 1);
    } else if (last == ']' && '['.allMatches(s).length < ']'.allMatches(s).length) {
      s = s.substring(0, s.length - 1);
    } else {
      break;
    }
  }
  return s;
}

/// Adresses web présentes dans [text] : (début, fin, adresse complète).
List<(int, int, String)> bareUrls(String text) => [
      for (final m in kBareUrl.allMatches(text))
        if (_trimUrl(m.group(0)!) case final u when u.length > 4 && !u.endsWith('://'))
          (m.start, m.start + u.length, u.toLowerCase().startsWith('www.') ? 'https://$u' : u),
    ];

/// Contrôleur de texte qui affiche la mise en forme en ligne
/// (**gras**, *italique*, ++souligné++, ~~barré~~, `code`, [lien](url)).
///
/// Quand le champ a le focus, les balises restent visibles en gris clair
/// pour pouvoir les modifier ; sinon elles sont masquées et seul le texte
/// mis en forme apparaît.
class InlineController extends TextEditingController {
  InlineController({super.text, this.formatting = true});

  /// Désactivé pour les blocs de code.
  bool formatting;
  bool _revealMarkers = false;

  set revealMarkers(bool v) {
    if (v == _revealMarkers) return;
    _revealMarkers = v;
    notifyListeners();
  }

  bool get hasMarkers => formatting && parseInline(text).any((t) => t.marker);

  /// Lien sous le curseur, s'il y en a un.
  String? linkAtCursor() => linkAt(selection.baseOffset);

  /// Lien à la position [off] : [texte](lien), lien vers une page, ou adresse
  /// web écrite telle quelle (https://…, www.…).
  String? linkAt(int off) {
    if (!formatting || off < 0) return null;
    var pos = 0;
    for (final t in parseInline(text)) {
      final end = pos + t.text.length;
      if (off >= pos && off <= end) {
        if (t.link != null) return t.link;
        if (!t.marker && !t.styles.contains(InlineStyle.code)) {
          for (final (a, b, url) in bareUrls(t.text)) {
            if (off >= pos + a && off <= pos + b) return url;
          }
        }
      }
      pos = end;
    }
    return null;
  }

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    if (!formatting || text.isEmpty) {
      return super.buildTextSpan(context: context, style: style, withComposing: withComposing);
    }
    final tokens = parseInline(text);
    if (!tokens.any((t) => t.marker) && !kBareUrl.hasMatch(text)) {
      return super.buildTextSpan(context: context, style: style, withComposing: withComposing);
    }
    final n = context.nn;
    final base = style ?? const TextStyle();
    final children = <TextSpan>[];
    for (final t in tokens) {
      var s = base;
      if (t.styles.contains(InlineStyle.bold)) s = s.copyWith(fontWeight: FontWeight.w700);
      if (t.styles.contains(InlineStyle.italic)) s = s.copyWith(fontStyle: FontStyle.italic);
      final decos = <TextDecoration>[
        if (t.styles.contains(InlineStyle.underline) || t.link != null) TextDecoration.underline,
        if (t.styles.contains(InlineStyle.strike)) TextDecoration.lineThrough,
      ];
      if (decos.isNotEmpty) {
        s = s.copyWith(decoration: TextDecoration.combine(decos), decorationColor: t.link != null ? NColors.red : null);
      }
      if (t.styles.contains(InlineStyle.code)) {
        s = s.copyWith(
          fontFamily: kFontMono,
          fontSize: (base.fontSize ?? 16) * 0.9,
          backgroundColor: n.line.withValues(alpha: 0.6),
        );
      }
      if (t.link != null) {
        // Lien interne : texte normal souligné de rouge ; lien web : texte rouge lisible.
        final page = t.link!.startsWith(kPageLinkPrefix);
        s = s.copyWith(color: page ? n.fg : redText(context), fontWeight: page ? FontWeight.w600 : null);
      }
      if (t.marker) {
        s = _revealMarkers
            ? s.copyWith(color: n.mid.withValues(alpha: 0.7), fontWeight: FontWeight.w400, decoration: TextDecoration.none)
            : s.copyWith(fontSize: 0.01, color: Colors.transparent, letterSpacing: 0, decoration: TextDecoration.none);
      }
      if (t.link == null && !t.marker && !t.styles.contains(InlineStyle.code)) {
        // Adresses web écrites telles quelles : affichées comme des liens.
        final urls = bareUrls(t.text);
        if (urls.isNotEmpty) {
          var last = 0;
          for (final (a, b, _) in urls) {
            if (a > last) children.add(TextSpan(text: t.text.substring(last, a), style: s));
            children.add(TextSpan(
              text: t.text.substring(a, b),
              style: s.copyWith(
                color: redText(context),
                decoration: TextDecoration.underline,
                decorationColor: NColors.red,
              ),
            ));
            last = b;
          }
          if (last < t.text.length) children.add(TextSpan(text: t.text.substring(last), style: s));
          continue;
        }
      }
      children.add(TextSpan(text: t.text, style: s));
    }
    return TextSpan(style: base, children: children);
  }
}
