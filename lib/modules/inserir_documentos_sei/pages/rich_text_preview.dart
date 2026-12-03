import 'package:flutter/material.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// Prévia de um trecho HTML de documento, próxima do que o editor mostra:
/// parágrafos com alinhamento pela classe (`...Centralizado`, `...Justificado`,
/// `...Direita`) ou por `text-align`, recuo de primeira linha (`...Recuo...`),
/// negrito, itálico e sublinhado. `{{campo}}` aparece destacado.
class RichTextPreview extends StatelessWidget {
  const RichTextPreview({required this.html, super.key});
  final String html;

  static const _blockTags = {
    'p',
    'div',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'li',
    'blockquote',
    'ul',
    'ol',
    'table',
    'tr',
  };
  static final _placeholder = RegExp(r'\{\{[^{}]+\}\}');

  @override
  Widget build(BuildContext context) {
    final base = const TextStyle(
      color: Colors.black87,
      fontSize: 13,
      height: 1.4,
    );
    final placeholder = TextStyle(
      backgroundColor: Colors.amber.withValues(alpha: .35),
      color: Colors.brown.shade900,
    );
    final paragraphs = <Widget>[];
    final loose = <dom.Node>[];

    void flushLoose() {
      if (loose.isEmpty) return;
      final spans = [
        for (final node in loose) ..._inline(node, base, placeholder),
      ];
      loose.clear();
      if (spans.isEmpty) return;
      paragraphs.add(Text.rich(TextSpan(children: spans)));
    }

    void block(dom.Element element) {
      final hasBlockChildren = element.children.any(
        (child) => _blockTags.contains(child.localName),
      );
      if (hasBlockChildren) {
        for (final child in element.nodes) {
          if (child is dom.Element && _blockTags.contains(child.localName)) {
            flushLoose();
            block(child);
          } else {
            loose.add(child);
          }
        }
        flushLoose();
        return;
      }
      final classes = element.classes.join(' ').toLowerCase();
      final style = (element.attributes['style'] ?? '')
          .toLowerCase()
          .replaceAll(' ', '');
      final align =
          classes.contains('centraliz') || style.contains('text-align:center')
          ? TextAlign.center
          : classes.contains('justific') || style.contains('text-align:justify')
          ? TextAlign.justify
          : classes.contains('direita') || style.contains('text-align:right')
          ? TextAlign.right
          : TextAlign.left;
      final heading = RegExp(r'^h[1-6]$').hasMatch(element.localName ?? '');
      final spans = [
        if (classes.contains('recuo')) const TextSpan(text: '   '),
        for (final node in element.nodes)
          ..._inline(
            node,
            heading ? base.copyWith(fontWeight: FontWeight.bold) : base,
            placeholder,
          ),
      ];
      final empty = spans.every(
        (span) => span is TextSpan && (span.text ?? '').trim().isEmpty,
      );
      paragraphs.add(
        SizedBox(
          width: double.infinity,
          child: Text.rich(
            TextSpan(
              children: empty ? [TextSpan(text: ' ', style: base)] : spans,
            ),
            textAlign: align,
          ),
        ),
      );
    }

    for (final node in html_parser.parseFragment(html).nodes) {
      if (node is dom.Element && _blockTags.contains(node.localName)) {
        flushLoose();
        block(node);
      } else {
        loose.add(node);
      }
    }
    flushLoose();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 22),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: Colors.black12),
        borderRadius: BorderRadius.circular(4),
      ),
      child: DefaultTextStyle.merge(
        style: base,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: paragraphs.isEmpty
              ? [
                  Text(
                    'Modelo vazio.',
                    style: base.copyWith(color: Colors.black45),
                  ),
                ]
              : paragraphs,
        ),
      ),
    );
  }

  List<InlineSpan> _inline(dom.Node node, TextStyle style, TextStyle field) {
    if (node is dom.Text) {
      final text = node.text.replaceAll(RegExp(r'[ \t\r\n]+'), ' ');
      if (text.isEmpty) return const [];
      final spans = <InlineSpan>[];
      var start = 0;
      for (final match in _placeholder.allMatches(text)) {
        if (match.start > start) {
          spans.add(
            TextSpan(text: text.substring(start, match.start), style: style),
          );
        }
        spans.add(TextSpan(text: match[0], style: style.merge(field)));
        start = match.end;
      }
      if (start < text.length) {
        spans.add(TextSpan(text: text.substring(start), style: style));
      }
      return spans;
    }
    if (node is! dom.Element) return const [];
    final next = switch (node.localName) {
      'strong' || 'b' => style.copyWith(fontWeight: FontWeight.bold),
      'em' || 'i' => style.copyWith(fontStyle: FontStyle.italic),
      'u' => style.copyWith(decoration: TextDecoration.underline),
      's' ||
      'strike' ||
      'del' => style.copyWith(decoration: TextDecoration.lineThrough),
      _ => style,
    };
    if (node.localName == 'br') return [TextSpan(text: '\n', style: style)];
    return [for (final child in node.nodes) ..._inline(child, next, field)];
  }
}
