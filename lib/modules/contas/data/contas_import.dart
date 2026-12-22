import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:xml/xml.dart';
import 'package:path/path.dart' as p;

/// Lê OOXML sem executar macros nem alterar a pasta de trabalho original.
class ContasImport {
  static Future<Map<String, dynamic>> read(String path) async {
    if (path.toLowerCase().endsWith('.json')) {
      final data = jsonDecode(await File(path).readAsString());
      if (data is! Map || data['sheets'] is! List) {
        throw const FormatException('Arquivo de contas inválido.');
      }
      return Map<String, dynamic>.from(data);
    }
    final archive = ZipDecoder().decodeBytes(await File(path).readAsBytes());
    XmlDocument xml(String name) {
      final file = archive.findFile(name);
      if (file == null) throw FormatException('Parte Excel ausente: $name');
      return XmlDocument.parse(utf8.decode(file.content as List<int>));
    }

    List<XmlElement> elements(XmlNode n, String tag) =>
        n.findAllElements(tag).toList();
    Map<String, String> relations(String name) {
      if (archive.findFile(name) == null) return {};
      return {
        for (final r in elements(xml(name), 'Relationship'))
          r.getAttribute('Id')!: r.getAttribute('Target')!,
      };
    }

    final strings = archive.findFile('xl/sharedStrings.xml') == null
        ? <String>[]
        : elements(xml('xl/sharedStrings.xml'), 'si')
              .map((s) => elements(s, 't').map((t) => t.innerText).join())
              .toList();
    final stylesDoc = xml('xl/styles.xml');
    final palette = archive.findFile('xl/theme/theme1.xml') == null
        ? <String>[]
        : xml('xl/theme/theme1.xml').descendants
              .whereType<XmlElement>()
              .where((e) => e.name.local == 'clrScheme')
              .first
              .children
              .whereType<XmlElement>()
              .map(
                (e) =>
                    e.firstElementChild?.getAttribute('lastClr') ??
                    e.firstElementChild?.getAttribute('val') ??
                    'FFFFFF',
              )
              .toList();
    String? color(XmlElement? element) {
      if (element == null) return null;
      String? value = element.getAttribute('rgb');
      final theme = int.tryParse(element.getAttribute('theme') ?? '');
      if (value == null && theme != null && theme < palette.length) {
        // OOXML theme indices swap light/dark slots compared with clrScheme.
        final index = theme < 4 ? [1, 0, 3, 2][theme] : theme;
        value = palette[index];
      }
      if (value == null) {
        final indexed = int.tryParse(element.getAttribute('indexed') ?? '');
        const colors = [
          '000000',
          'FFFFFF',
          'FF0000',
          '00FF00',
          '0000FF',
          'FFFF00',
          'FF00FF',
          '00FFFF',
          '000000',
          'FFFFFF',
          'FF0000',
          '00FF00',
          '0000FF',
          'FFFF00',
          'FF00FF',
          '00FFFF',
          '800000',
          '008000',
          '000080',
          '808000',
          '800080',
          '008080',
          'C0C0C0',
          '808080',
          '9999FF',
          '993366',
          'FFFFCC',
          'CCFFFF',
          '660066',
          'FF8080',
          '0066CC',
          'CCCCFF',
          '000080',
          'FF00FF',
          'FFFF00',
          '00FFFF',
          '800080',
          '800000',
          '008080',
          '0000FF',
          '00CCFF',
          'CCFFFF',
          'CCFFCC',
          'FFFF99',
          '99CCFF',
          'FF99CC',
          'CC99FF',
          'FFCC99',
          '3366FF',
          '33CCCC',
          '99CC00',
          'FFCC00',
          'FF9900',
          'FF6600',
          '666699',
          '969696',
          '003366',
          '339966',
          '003300',
          '333300',
          '993300',
          '993366',
          '333399',
          '333333',
        ];
        if (indexed != null && indexed >= 0 && indexed < colors.length) {
          final custom = elements(
            stylesDoc,
            'indexedColors',
          ).firstOrNull?.children.whereType<XmlElement>().toList();
          value = custom != null && indexed < custom.length
              ? custom[indexed].getAttribute('rgb')
              : colors[indexed];
        }
      }
      if (value == null || !RegExp(r'^[0-9a-fA-F]{6,8}$').hasMatch(value)) {
        return null;
      }
      value = value.substring(value.length - 6);
      final tint = double.tryParse(element.getAttribute('tint') ?? '') ?? 0;
      final channels = [0, 2, 4].map((i) {
        final n = int.parse(value!.substring(i, i + 2), radix: 16);
        return (tint < 0 ? n * (1 + tint) : n + (255 - n) * tint)
            .round()
            .clamp(0, 255)
            .toRadixString(16)
            .padLeft(2, '0');
      }).join();
      return '#$channels';
    }

    XmlElement? child(XmlNode n, String tag) => n.findElements(tag).firstOrNull;
    final fonts = elements(
      stylesDoc,
      'fonts',
    ).first.children.whereType<XmlElement>().toList();
    final fills = elements(
      stylesDoc,
      'fills',
    ).first.children.whereType<XmlElement>().toList();
    final numberFormats = {
      for (final n in elements(stylesDoc, 'numFmt'))
        n.getAttribute('numFmtId'): n.getAttribute('formatCode'),
    };
    Map<String, dynamic> font(XmlElement f, {bool differential = false}) => {
      if (!differential || child(f, 'name') != null)
        'font': child(f, 'name')?.getAttribute('val'),
      if (!differential || child(f, 'u') != null)
        'underline': child(f, 'u') != null,
      if (!differential || child(f, 'color') != null)
        'fg': color(child(f, 'color')),
      if (!differential || child(f, 'b') != null) 'bold': child(f, 'b') != null,
      if (!differential || child(f, 'i') != null)
        'italic': child(f, 'i') != null,
      if (!differential || child(f, 'sz') != null)
        'size':
            double.tryParse(child(f, 'sz')?.getAttribute('val') ?? '') ?? 11,
    };
    final styles = elements(stylesDoc, 'cellXfs').first.children
        .whereType<XmlElement>()
        .map((xf) {
          final fill = fills[int.parse(xf.getAttribute('fillId') ?? '0')];
          return {
            ...font(fonts[int.parse(xf.getAttribute('fontId') ?? '0')]),
            'bg': color(elements(fill, 'fgColor').firstOrNull),
            'format': int.parse(xf.getAttribute('numFmtId') ?? '0'),
            'numberFormat': numberFormats[xf.getAttribute('numFmtId')],
            'align': child(xf, 'alignment')?.getAttribute('horizontal'),
            'wrap': child(xf, 'alignment')?.getAttribute('wrapText') == '1',
          };
        })
        .toList();
    final dxfs =
        elements(stylesDoc, 'dxfs').firstOrNull?.children
            .whereType<XmlElement>()
            .map(
              (d) => {
                if (child(d, 'font') != null)
                  ...font(child(d, 'font')!, differential: true),
                'bg': color(elements(d, 'fgColor').firstOrNull),
              },
            )
            .toList() ??
        [];
    final workbook = xml('xl/workbook.xml');
    final rels = relations('xl/_rels/workbook.xml.rels');
    final sheets = <Map<String, dynamic>>[];
    for (final entry in elements(workbook, 'sheet')) {
      final target = rels[entry.getAttribute('r:id')];
      if (target == null) continue;
      final part = p.posix.normalize(
        target.startsWith('/') ? target.substring(1) : 'xl/$target',
      );
      final doc = xml(part);
      final cells = <String, dynamic>{};
      final shared = <String, (String, String)>{};
      for (final c in elements(doc, 'c')) {
        final f = child(c, 'f');
        if (f?.getAttribute('t') == 'shared' && f!.innerText.isNotEmpty) {
          shared[f.getAttribute('si')!] = (c.getAttribute('r')!, f.innerText);
        }
      }
      for (final c in elements(doc, 'c')) {
        final ref = c.getAttribute('r')!;
        final type = c.getAttribute('t');
        final raw = child(c, 'v')?.innerText;
        final formula = child(c, 'f');
        var formulaText = formula?.innerText;
        if (formula != null && formulaText!.isEmpty) {
          final source = shared[formula.getAttribute('si')];
          if (source == null) {
            throw const FormatException('Fórmula compartilhada sem origem.');
          }
          formulaText = translateFormula(source.$2, source.$1, ref);
        }
        cells[ref] = {
          'v': type == 's'
              ? strings[int.parse(raw!)]
              : type == 'inlineStr'
              ? elements(c, 't').map((t) => t.innerText).join()
              : num.tryParse(raw ?? '') ?? raw ?? '',
          if (formula != null) 'f': formulaText,
          's': int.parse(c.getAttribute('s') ?? '0'),
        };
      }
      final sheetRels = relations(
        '${p.posix.dirname(part)}/_rels/${p.posix.basename(part)}.rels',
      );
      for (final value in sheetRels.values.where(
        (v) => v.contains('comments'),
      )) {
        final commentsPart = p.posix.normalize(
          value.startsWith('/')
              ? value.substring(1)
              : '${p.posix.dirname(part)}/$value',
        );
        for (final c in elements(xml(commentsPart), 'comment')) {
          final ref = c.getAttribute('ref')!;
          cells.putIfAbsent(ref, () => <String, dynamic>{'v': '', 's': 0});
          cells[ref]['note'] = elements(c, 't').map((t) => t.innerText).join();
        }
      }
      final pane = elements(doc, 'pane').firstOrNull;
      final rows = {
        for (final r in elements(doc, 'row'))
          r.getAttribute('r')!: {
            'height': double.tryParse(r.getAttribute('ht') ?? ''),
            'hidden': r.getAttribute('hidden') == '1',
          },
      };
      final cols = <String, dynamic>{};
      for (final col in elements(doc, 'col')) {
        for (
          var i = int.parse(col.getAttribute('min')!);
          i <= int.parse(col.getAttribute('max')!);
          i++
        ) {
          cols['$i'] = {
            'width':
                (double.tryParse(col.getAttribute('width') ?? '') ?? 12) * 7 +
                5,
            'hidden': col.getAttribute('hidden') == '1',
          };
        }
      }
      final cf = <Map<String, dynamic>>[];
      for (final ruleSet in elements(doc, 'conditionalFormatting')) {
        for (final rule in ruleSet.findElements('cfRule')) {
          final id = int.tryParse(rule.getAttribute('dxfId') ?? '');
          cf.add({
            'ranges': ruleSet.getAttribute('sqref'),
            'type': rule.getAttribute('type'),
            'operator': rule.getAttribute('operator'),
            'formula': rule
                .findElements('formula')
                .map((f) => f.innerText)
                .toList(),
            'style': id != null && id < dxfs.length ? dxfs[id] : {},
            'priority':
                int.tryParse(rule.getAttribute('priority') ?? '') ?? 999,
          });
        }
      }
      final dimension =
          elements(doc, 'dimension').firstOrNull?.getAttribute('ref') ??
          'A1:AM150';
      sheets.add({
        'name': entry.getAttribute('name'),
        'hidden': entry.getAttribute('state') == 'hidden',
        'cells': cells,
        'rows': rows,
        'cols': cols,
        'dimension': dimension,
        'freezeRows': int.tryParse(pane?.getAttribute('ySplit') ?? '') ?? 0,
        'freezeCols': int.tryParse(pane?.getAttribute('xSplit') ?? '') ?? 0,
        'merges': elements(
          doc,
          'mergeCell',
        ).map((m) => m.getAttribute('ref')).toList(),
        'cf': cf,
        'collapsed': <int>[],
      });
    }
    return {
      'version': 1,
      'name': p.basename(path),
      'styles': styles,
      'sheets': sheets,
      'rules': [],
      'pending': [],
      'seen': [],
      'active': sheets.indexWhere((s) => s['name'] != 'BDados'),
    };
  }

  static String translateFormula(String formula, String from, String to) {
    (int, int) position(String ref) {
      final m = RegExp(r'^([A-Z]+)(\d+)$').firstMatch(ref)!;
      return (
        int.parse(m[2]!),
        m[1]!.codeUnits.fold(0, (a, c) => a * 26 + c - 64),
      );
    }

    String letters(int n) {
      var s = '';
      while (n > 0) {
        s = String.fromCharCode(65 + (n - 1) % 26) + s;
        n = (n - 1) ~/ 26;
      }
      return s;
    }

    final a = position(from), b = position(to);
    return formula.splitMapJoin(
      RegExp(r'"(?:[^"]|"")*"'),
      onMatch: (m) => m[0]!,
      onNonMatch: (text) => text.replaceAllMapped(
        RegExp(r'(\$?)([A-Z]+)(\$?)(\d+)'),
        (m) {
          final c = position('${m[2]}1').$2 + (m[1] == r'$' ? 0 : b.$2 - a.$2);
          final r = int.parse(m[4]!) + (m[3] == r'$' ? 0 : b.$1 - a.$1);
          return '${m[1]}${letters(c)}${m[3]}$r';
        },
      ),
    );
  }
}
