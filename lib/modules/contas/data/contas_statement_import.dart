import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:gestor_ufu/platform/services/poppler.dart';

class ContasStatementBatch {
  const ContasStatementBatch({
    required this.format,
    required this.transactions,
    required this.keys,
  });

  final String format;
  final List<Map<String, dynamic>> transactions;
  final List<String> keys;
}

/// Lê extratos bancários e converte cada movimento em lançamento para revisão.
/// Nenhum movimento é lançado diretamente em uma conta.
class ContasStatementImport {
  static Future<ContasStatementBatch> read(
    String path, {
    int? defaultYear,
  }) async {
    final file = File(path);
    if (path.trim().isEmpty || !await file.exists()) {
      throw StateError('Arquivo de extrato não encontrado: $path');
    }
    final extension = p.extension(path).toLowerCase();
    final bytes = await file.readAsBytes();
    final text = _decodeText(bytes);
    if (extension == '.ofx' || _looksLikeOfx(text)) {
      return _ofx(text);
    }
    if (extension == '.csv' || extension == '.txt') {
      return _csv(text, defaultYear: defaultYear);
    }
    if (extension == '.pdf') {
      final pages = await Poppler.paginasDeTexto(path);
      final pdfText = pages.join('\n');
      if (pdfText.trim().isEmpty) {
        throw const FormatException(
          'O PDF não tem camada de texto pesquisável; este arquivo digitalizado precisa de OCR.',
        );
      }
      return _pdf(pdfText, p.basename(path), defaultYear: defaultYear);
    }
    throw FormatException('Formato não suportado para extrato: $extension.');
  }

  static String _decodeText(List<int> bytes) {
    try {
      return utf8.decode(bytes);
    } on FormatException {
      // Banks commonly export OFX/CSV using a Windows single-byte encoding.
      return latin1.decode(bytes);
    }
  }

  static bool _looksLikeOfx(String text) =>
      RegExp(r'<OFX|<STMTTRN', caseSensitive: false).hasMatch(text);

  static ContasStatementBatch _ofx(String text) {
    String tag(String block, String name) =>
        RegExp(
          '<$name>([^<\\r\\n]*)',
          caseSensitive: false,
        ).firstMatch(block)?.group(1)?.trim() ??
        '';

    final bank = tag(text, 'ORG').isNotEmpty
        ? tag(text, 'ORG')
        : tag(text, 'BANKID');
    final account = tag(text, 'ACCTID');
    final transactions = <Map<String, dynamic>>[];
    final keys = <String>[];
    for (final match in RegExp(
      r'<STMTTRN>([\s\S]*?)</STMTTRN>',
      caseSensitive: false,
    ).allMatches(text)) {
      final block = match.group(1)!;
      final date = tag(block, 'DTPOSTED');
      final amountText = tag(block, 'TRNAMT');
      final description = tag(block, 'MEMO').isNotEmpty
          ? tag(block, 'MEMO')
          : tag(block, 'NAME');
      final fitId = tag(block, 'FITID');
      if (!RegExp(r'^\d{8}').hasMatch(date) || description.isEmpty) continue;
      final amount = _money(amountText);
      final day = int.parse(date.substring(6, 8));
      final month = int.parse(date.substring(4, 6));
      final year = int.parse(date.substring(0, 4));
      final installment = RegExp(
        r'(?:\s|\u00a0)(\d{1,3})/(\d{1,3})(?:\s|$)',
      ).firstMatch(description);
      final transaction = <String, dynamic>{
        'amount': amount,
        'day': day,
        'month': month,
        'year': year,
        'description': description,
        'installment': int.tryParse(installment?.group(1) ?? '') ?? 1,
        'total': int.tryParse(installment?.group(2) ?? '') ?? 1,
        'bank': bank,
        'type': tag(block, 'TRNTYPE'),
        'id': fitId,
      };
      final fallback = '$date|$amount|$description';
      transactions.add(transaction);
      keys.add('$bank|$account|${fitId.isNotEmpty ? fitId : fallback}');
    }
    if (transactions.isEmpty) {
      throw const FormatException('O OFX não contém movimentações legíveis.');
    }
    return ContasStatementBatch(
      format: 'OFX',
      transactions: transactions,
      keys: keys,
    );
  }

  static ContasStatementBatch _csv(String text, {int? defaultYear}) {
    final records = _parseDelimited(text);
    if (records.isEmpty) {
      throw const FormatException('O CSV de extrato está vazio.');
    }
    String normalize(String value) => value
        .replaceFirst('\uFEFF', '')
        .trim()
        .toLowerCase()
        .replaceAll('ç', 'c')
        .replaceAll('ã', 'a')
        .replaceAll('á', 'a')
        .replaceAll('é', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ú', 'u');

    final headers = records.first.map(normalize).toList();
    final dataIndex = headers.indexOf('data');
    final amountIndex = headers.indexOf('valor');
    final descriptionIndex = headers.indexOf('descricao');
    if (dataIndex < 0 || amountIndex < 0 || descriptionIndex < 0) {
      throw const FormatException(
        'CSV exige cabeçalho data;valor;descricao. Pode incluir banco;tipo;id;parcela;total.',
      );
    }
    String value(List<String> row, String name) {
      final index = headers.indexOf(name);
      return index >= 0 && index < row.length ? row[index].trim() : '';
    }

    final transactions = <Map<String, dynamic>>[];
    final keys = <String>[];
    for (final row
        in records
            .skip(1)
            .where((row) => row.any((v) => v.trim().isNotEmpty))) {
      if (dataIndex >= row.length ||
          amountIndex >= row.length ||
          descriptionIndex >= row.length) {
        throw const FormatException(
          'Há uma linha CSV com menos colunas que o cabeçalho.',
        );
      }
      final dateText = row[dataIndex].trim();
      final date = _date(dateText, defaultYear: defaultYear);
      final amount = _money(row[amountIndex]);
      final description = row[descriptionIndex].trim();
      if (description.isEmpty) {
        throw const FormatException('Há uma movimentação CSV sem descrição.');
      }
      final bank = value(row, 'banco');
      final type = value(row, 'tipo');
      final id = value(row, 'id');
      final transaction = <String, dynamic>{
        'amount': amount,
        'day': date.day,
        'month': date.month,
        'year': date.year,
        'description': description,
        'installment': int.tryParse(value(row, 'parcela')) ?? 1,
        'total': int.tryParse(value(row, 'total')) ?? 1,
        'bank': bank,
        'type': type,
        'id': id,
      };
      transactions.add(transaction);
      keys.add(
        'csv|$bank|${id.isNotEmpty ? id : '$dateText|$amount|$description'}',
      );
    }
    if (transactions.isEmpty) {
      throw const FormatException(
        'O CSV não contém movimentações para importar.',
      );
    }
    return ContasStatementBatch(
      format: 'CSV',
      transactions: transactions,
      keys: keys,
    );
  }

  static ContasStatementBatch _pdf(
    String text,
    String source, {
    int? defaultYear,
  }) {
    final dateAtStart = RegExp(r'^\s*(\d{2}[/.\-]\d{2}(?:[/.\-]\d{2,4})?)\s+');
    final lines = <String>[];
    var current = '';
    for (final line in text.split(RegExp(r'\r?\n'))) {
      if (dateAtStart.hasMatch(line)) {
        if (current.isNotEmpty) lines.add(current);
        current = line.trim();
      } else if (current.isNotEmpty && line.trim().isNotEmpty) {
        current = '$current ${line.trim()}';
      }
    }
    if (current.isNotEmpty) lines.add(current);

    final amountPattern = RegExp(
      r'(?<!\d)-?\s*(?:R\$\s*)?(?:\d{1,3}(?:\.\d{3})+|\d+)(?:,\d{2}|\.\d{2})(?:\s*[DC])?(?:-)?',
      caseSensitive: false,
    );
    final transactions = <Map<String, dynamic>>[];
    final keys = <String>[];
    for (final line in lines) {
      final dateMatch = dateAtStart.firstMatch(line);
      if (dateMatch == null) continue;
      final dateText = dateMatch.group(1)!;
      final remainder = line.substring(dateMatch.end);
      final amounts = amountPattern.allMatches(remainder).toList();
      if (amounts.isEmpty) continue;
      // Extratos em PDF costumam ter valor da movimentação e saldo; o primeiro
      // valor monetário depois da data é o lançamento, os seguintes são saldo.
      final amountMatch = amounts.first;
      final amount = _money(amountMatch.group(0)!);
      var description = remainder.replaceAll(amountPattern, ' ');
      description = description
          .replaceAll(RegExp(r'\s+'), ' ')
          .replaceAll(RegExp(r'\b[DC]\b', caseSensitive: false), ' ')
          .trim();
      if (description.isEmpty ||
          RegExp(
            r'^(saldo anterior|saldo final|total|subtotal)$',
            caseSensitive: false,
          ).hasMatch(description)) {
        continue;
      }
      final date = _date(dateText, defaultYear: defaultYear);
      final transaction = <String, dynamic>{
        'amount': amount,
        'day': date.day,
        'month': date.month,
        'year': date.year,
        'description': description,
        'installment': 1,
        'total': 1,
        'bank': source,
        'type': '',
        'id': '',
        'reason':
            'Importado de PDF; confira valor e descrição antes de classificar.',
      };
      transactions.add(transaction);
      keys.add('pdf|$source|$dateText|$amount|${description.toLowerCase()}');
    }
    if (transactions.isEmpty) {
      throw const FormatException(
        'Não encontrei linhas com data, descrição e valor no PDF. Revise o formato do extrato; PDFs digitalizados exigem OCR.',
      );
    }
    return ContasStatementBatch(
      format: 'PDF',
      transactions: transactions,
      keys: keys,
    );
  }

  static DateTime _date(String value, {int? defaultYear}) {
    final iso = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value);
    if (iso != null) {
      return _validatedDate(
        int.parse(iso.group(1)!),
        int.parse(iso.group(2)!),
        int.parse(iso.group(3)!),
      );
    }
    final dmy = RegExp(
      r'^(\d{1,2})[/.\-](\d{1,2})(?:[/.\-](\d{2,4}))?$',
    ).firstMatch(value);
    if (dmy == null) {
      throw FormatException('Data inválida no extrato: $value');
    }
    final yearText = dmy.group(3);
    final year = yearText == null
        ? (defaultYear ?? DateTime.now().year)
        : int.parse(yearText.length == 2 ? '20$yearText' : yearText);
    return _validatedDate(
      year,
      int.parse(dmy.group(2)!),
      int.parse(dmy.group(1)!),
    );
  }

  static DateTime _validatedDate(int year, int month, int day) {
    final result = DateTime(year, month, day);
    if (result.year != year || result.month != month || result.day != day) {
      throw const FormatException('Data inválida no extrato.');
    }
    return result;
  }

  static int _money(String value) {
    var text = value.trim().replaceAll(
      RegExp(r'R\$|\s', caseSensitive: false),
      '',
    );
    var negative = text.startsWith('-') || text.endsWith('-');
    if (text.endsWith('D') || text.endsWith('d')) negative = true;
    if (text.endsWith('C') || text.endsWith('c')) negative = false;
    text = text.replaceAll(RegExp(r'[DCdc]$'), '').replaceAll('-', '');
    if (text.endsWith('-')) text = text.substring(0, text.length - 1);
    if (text.contains(',')) {
      text = text.replaceAll('.', '').replaceFirst(',', '.');
    } else if (RegExp(r'^\d{1,3}(?:\.\d{3})+$').hasMatch(text)) {
      text = text.replaceAll('.', '');
    }
    final amount = double.tryParse(text);
    if (amount == null || !amount.isFinite) {
      throw FormatException('Valor inválido no extrato: $value');
    }
    final cents = (amount.abs() * 100).round();
    return negative ? -cents : cents;
  }

  static List<List<String>> _parseDelimited(String text) {
    final firstLine = text.split(RegExp(r'\r?\n')).first;
    final delimiter = firstLine.contains(';') ? ';' : ',';
    final records = <List<String>>[];
    var row = <String>[];
    var field = StringBuffer();
    var quoted = false;
    for (var index = 0; index < text.length; index++) {
      final char = text[index];
      if (char == '"') {
        if (quoted && index + 1 < text.length && text[index + 1] == '"') {
          field.write('"');
          index++;
        } else {
          quoted = !quoted;
        }
      } else if (!quoted && (char == delimiter || char == '\n')) {
        row.add(field.toString().replaceFirst(RegExp(r'\r$'), ''));
        field = StringBuffer();
        if (char == '\n') {
          records.add(row);
          row = <String>[];
        }
      } else {
        field.write(char);
      }
    }
    if (quoted) throw const FormatException('CSV contém aspas sem fechamento.');
    if (field.isNotEmpty || row.isNotEmpty) {
      row.add(field.toString());
      records.add(row);
    }
    return records
        .where((row) => row.any((cell) => cell.trim().isNotEmpty))
        .toList();
  }
}
