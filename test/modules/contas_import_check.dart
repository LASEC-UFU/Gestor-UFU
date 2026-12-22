// Executar diretamente com dart --disable-dart-dev, sem assets nativos do Flutter.
import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:gestor_ufu/modules/contas/data/contas_import.dart';

void check(bool value, String message) {
  if (!value) throw StateError(message);
}

Future<void> main() async {
  check(
    ContasImport.translateFormula(r'SUM($A1:B$2)+"A1"', 'B2', 'D4') ==
        r'SUM($A3:D$2)+"A1"',
    'Referências absolutas e textos',
  );
  final temp = await Directory.systemTemp.createTemp('gestor_contas_test_');
  try {
    final archive = Archive();
    void part(String name, String content) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    }

    part(
      'xl/workbook.xml',
      '<workbook xmlns:r="rel"><sheets><sheet name="2027" sheetId="1" r:id="rId1"/></sheets></workbook>',
    );
    part(
      'xl/_rels/workbook.xml.rels',
      '<Relationships><Relationship Id="rId1" Target="worksheets/sheet1.xml"/></Relationships>',
    );
    part(
      'xl/styles.xml',
      '<styleSheet><fonts count="1"><font><sz val="11"/><color rgb="FF123456"/></font></fonts><fills count="1"><fill><patternFill patternType="solid"><fgColor rgb="FFABCDEF"/></patternFill></fill></fills><cellXfs count="1"><xf fontId="0" fillId="0" numFmtId="2"/></cellXfs><dxfs count="0"/></styleSheet>',
    );
    part(
      'xl/worksheets/sheet1.xml',
      '<worksheet><dimension ref="A1:AM20"/><sheetViews><sheetView><pane xSplit="4" ySplit="3" state="frozen"/></sheetView></sheetViews><cols><col min="3" max="3" width="30"/></cols><sheetData><row r="1"><c r="E1"><f t="shared" si="0" ref="E1:F1">SUM(A1:B1)</f><v>3</v></c><c r="F1"><f t="shared" si="0"/><v>4</v></c><c r="C1" t="inlineStr"><is><t>Conta de teste</t></is></c></row></sheetData><mergeCells><mergeCell ref="C2:D2"/></mergeCells></worksheet>',
    );
    part(
      'xl/worksheets/_rels/sheet1.xml.rels',
      '<Relationships><Relationship Id="rId1" Target="../comments1.xml"/></Relationships>',
    );
    part(
      'xl/comments1.xml',
      '<comments><commentList><comment ref="E1"><text><t>Anotação preservada</t></text></comment></commentList></comments>',
    );
    final file = File('${temp.path}/teste.xlsm');
    await file.writeAsBytes(ZipEncoder().encode(archive)!);
    final data = await ContasImport.read(file.path);
    final sheet = (data['sheets'] as List).single as Map;
    check(sheet['freezeCols'] == 4 && sheet['freezeRows'] == 3, 'Congelamento');
    check(sheet['cells']['F1']['f'] == 'SUM(B1:C1)', 'Fórmula compartilhada');
    check(sheet['cells']['E1']['note'] == 'Anotação preservada', 'Comentário');
    check(sheet['cells']['C1']['v'] == 'Conta de teste', 'Texto inline');
    check(sheet['merges'].single == 'C2:D2', 'Mesclagem');
    check((data['styles'] as List).single['bg'] == '#abcdef', 'Cor de fundo');
    check((data['styles'] as List).single['fg'] == '#123456', 'Cor de texto');
    final json = File('${temp.path}/copia.json');
    await json.writeAsString(jsonEncode(data));
    final restored = await ContasImport.read(json.path);
    check(jsonEncode(restored) == jsonEncode(data), 'Cópia JSON completa');
    stdout.writeln('9 verificações de importação passaram.');
  } finally {
    await temp.delete(recursive: true);
  }
}
