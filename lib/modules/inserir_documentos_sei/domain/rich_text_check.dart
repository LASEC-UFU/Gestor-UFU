import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// Parágrafo (bloco de nível superior) de um trecho HTML, reduzido ao que a
/// conferência do preenchimento compara: texto, classes e trechos em negrito.
class RichTextBlock {
  const RichTextBlock({
    required this.classes,
    required this.text,
    required this.bold,
  });
  final Set<String> classes;
  final String text, bold;
}

String _normalize(String value) =>
    value.replaceAll(' ', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

/// Blocos de nível superior de [html]; `null` quando há texto solto fora de
/// um bloco (o editor o colocaria num parágrafo próprio).
List<RichTextBlock>? richTextBlocks(String html) {
  final blocks = <RichTextBlock>[];
  for (final node in html_parser.parseFragment(html).nodes) {
    if (node is dom.Text) {
      if (_normalize(node.text).isEmpty) continue;
      return null;
    }
    if (node is! dom.Element) continue;
    blocks.add(
      RichTextBlock(
        classes: node.classes.toSet(),
        text: _normalize(node.text),
        bold: _normalize(
          node.querySelectorAll('strong, b').map((e) => e.text).join(' '),
        ),
      ),
    );
  }
  return blocks;
}

/// Texto de [html] com espaços normalizados e um espaço entre blocos.
String richPlainText(String html) => _normalize(
  html_parser
      .parseFragment(html)
      .nodes
      .map((node) => _normalize(node.text ?? ''))
      .where((text) => text.isNotEmpty)
      .join(' '),
);

String _short(String text) =>
    text.length <= 60 ? text : '${text.substring(0, 57)}…';

/// Primeira diferença entre o HTML enviado ao editor ([expected]) e o HTML
/// que o editor guardou ([actual]); `null` quando texto, classes de
/// parágrafo e negrito foram mantidos.
String? richTextDifference(String expected, String actual) {
  if (richPlainText(expected) != richPlainText(actual)) {
    return 'O texto no editor difere do modelo preenchido.';
  }
  final wanted = richTextBlocks(expected);
  if (wanted == null) return null;
  final got = richTextBlocks(actual) ?? const [];
  if (wanted.length != got.length) {
    return 'O editor ficou com ${got.length} parágrafos; o modelo tem ${wanted.length}.';
  }
  for (var i = 0; i < wanted.length; i++) {
    final missing = wanted[i].classes.difference(got[i].classes);
    if (missing.isNotEmpty) {
      return 'O parágrafo ${i + 1} ("${_short(wanted[i].text)}") ficou sem a formatação ${missing.join(', ')}.';
    }
    if (wanted[i].bold != got[i].bold) {
      return 'O parágrafo ${i + 1} ("${_short(wanted[i].text)}") não manteve o negrito do modelo.';
    }
  }
  return null;
}
