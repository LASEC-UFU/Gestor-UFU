import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_windows/webview_windows.dart';
import 'package:gestor_ufu/platform/services/key_value_store.dart';
import 'package:gestor_ufu/platform/shell/module_scaffold.dart';
import 'package:gestor_ufu/platform/ui/leitor_comentado/webview_local.dart';
import '../data/contas_import.dart';
import '../data/contas_statement_import.dart';
import '../data/contas_bootstrap.dart';
import '../application/contas_commands.dart';
import '../widgets/contas_pointer_bridge.dart';

class ContasPage extends StatefulWidget {
  const ContasPage({super.key, required this.store});
  final KeyValueStore store;
  @override
  State<ContasPage> createState() => _ContasPageState();
}

class _ContasPageState extends State<ContasPage> {
  final controller = WebviewController();
  StreamSubscription<dynamic>? messages;
  Future<void> writing = Future.value();
  Future<void> clipboardAccess = Future.value();
  bool initialized = false;
  String? error;

  @override
  void initState() {
    super.initState();
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    try {
      if (!Platform.isWindows) {
        throw StateError('O módulo de contas usa o WebView2 do Windows.');
      }
      await WebviewLocal.ambiente();
      await WebviewLocal.exigirRuntime();
      await controller.initialize();
      messages = controller.webMessage.listen(
        (event) => unawaited(_message(event)),
      );
      final html = await rootBundle.loadString('assets/contas/editor.html');
      final engine = await rootBundle.loadString('assets/contas/engine.js');
      await controller.loadStringContent(
        html.replaceFirst('/*ENGINE*/', engine),
      );
      if (mounted) setState(() => initialized = true);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  Future<void> _script(String source) async {
    if (mounted && controller.value.isInitialized) {
      await controller.executeScript(source);
    }
  }

  Future<void> _openEditorAt(Offset position, Size viewport) async {
    try {
      await _script(
        'window.openContasCellEditorAt?.(${jsonEncode({'x': position.dx, 'y': position.dy, 'width': viewport.width, 'height': viewport.height, 'windowMs': ContasPointerBridge.systemDoubleClickInterval.inMilliseconds})})',
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Não foi possível abrir o editor. Tente novamente.'),
          ),
        );
      }
    }
  }

  Future<void> _message(dynamic event) async {
    if (event is! Map) return;
    try {
      switch (event['type']) {
        case 'ready':
          await _script(
            'window.contasNativePointerBridge = true; window.contasNativeClipboardBridge = true',
          );
          await widget.store.reload();
          final saved = await ContasBootstrap.load(
            read: () => widget.store.readJson(contasStorageKey),
            save: (data) => widget.store.writeJson(contasStorageKey, data),
          );
          if (saved != null) await _script('loadBook(${jsonEncode(saved)})');
        case 'clipboardWrite':
          final text = (event['data'] as Map?)?['text'];
          if (text is! String || text.length > 2000000) return;
          clipboardAccess = clipboardAccess
              .catchError((Object _) {})
              .then((_) => Clipboard.setData(ClipboardData(text: text)));
          await clipboardAccess;
        case 'clipboardRead':
          final id = (event['data'] as Map?)?['id'];
          if (id is! String) return;
          clipboardAccess = clipboardAccess.catchError((Object _) {}).then((
            _,
          ) async {
            final data = await Clipboard.getData(Clipboard.kTextPlain);
            await _script(
              'window.receiveContasClipboard(${jsonEncode({'id': id, 'text': data?.text ?? ''})})',
            );
          });
          await clipboardAccess;
        case 'save':
          final data = event['data'];
          final json = jsonEncode(data);
          writing = writing
              .catchError((Object _) {})
              .then(
                (_) =>
                    widget.store.writeJson(contasStorageKey, jsonDecode(json)),
              );
          await writing;
          await _script('window.saved()');
        case 'import':
          final pick = await FilePicker.platform.pickFiles(
            type: FileType.custom,
            allowedExtensions: ['xlsm', 'xlsx', 'json'],
          );
          final path = pick?.files.single.path;
          if (path == null) return;
          if (!mounted) return;
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Importar pasta de contas?'),
              content: const Text(
                'A pasta atual será substituída no módulo. Salve uma cópia JSON antes caso precise mantê-la. O arquivo Excel de origem será apenas lido.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Importar'),
                ),
              ],
            ),
          );
          if (confirmed != true) return;
          final data = await ContasImport.read(path);
          await writing.catchError((Object _) {});
          await widget.store.writeJson(contasStorageKey, data);
          await _script('loadBook(${jsonEncode(data)})');
        case 'export':
          if (event['data'] == null) {
            throw StateError('Crie ou importe uma pasta.');
          }
          final path = await FilePicker.platform.saveFile(
            dialogTitle: 'Salvar cópia das contas',
            fileName: 'contas.json',
            type: FileType.custom,
            allowedExtensions: ['json'],
          );
          if (path != null) {
            await File(path).writeAsString(
              const JsonEncoder.withIndent('  ').convert(event['data']),
              flush: true,
            );
          }
        case 'csv':
          if (event['data'] == null) {
            throw StateError('Crie ou importe uma pasta.');
          }
          final path = await FilePicker.platform.saveFile(
            fileName: 'contas.csv',
            type: FileType.custom,
            allowedExtensions: ['csv'],
          );
          if (path != null) {
            final raw = await controller.executeScript('window.csvData()');
            final text = '$raw';
            await File(path).writeAsString('\uFEFF$text', flush: true);
          }
        case 'ofx':
          final settings = (event['data'] as Map?)?['settings'] as Map?;
          final location = settings?['statementPath'] as String? ?? '';
          String? initialDirectory;
          if (location.isNotEmpty) {
            if (await Directory(location).exists()) {
              initialDirectory = location;
            } else if (await File(location).exists()) {
              initialDirectory = File(location).parent.path;
            }
          }
          final pick = await FilePicker.platform.pickFiles(
            type: FileType.custom,
            allowedExtensions: ['ofx', 'csv', 'txt', 'pdf'],
            initialDirectory: initialDirectory,
          );
          final path = pick?.files.single.path;
          if (path == null) return;
          final workbook = event['data'] as Map?;
          final sheets = workbook?['sheets'] as List? ?? const [];
          final active = (workbook?['active'] as num?)?.toInt() ?? 0;
          final activeSheet = active >= 0 && active < sheets.length
              ? sheets[active] as Map?
              : null;
          final defaultYear = int.tryParse('${activeSheet?['name'] ?? ''}');
          final batch = await ContasStatementImport.read(
            path,
            defaultYear: defaultYear,
          );
          await _script(
            'window.importStatementBatch(${jsonEncode(batch.transactions)}, '
            '${jsonEncode(batch.keys)}, ${jsonEncode(batch.format)}, '
            '${jsonEncode(path)})',
          );
      }
    } catch (e) {
      await _script('window.saveError(${jsonEncode('$e')})');
    }
  }

  @override
  void dispose() {
    unawaited(messages?.cancel());
    unawaited(controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ModuleScaffold(
    moduleId: 'contas',
    maxWidth: double.infinity,
    body: error != null
        ? Center(child: SelectableText(error!))
        : initialized
        ? ContasPointerBridge(
            onDoubleTap: (position, viewport) =>
                unawaited(_openEditorAt(position, viewport)),
            child: Webview(controller),
          )
        : const Center(child: CircularProgressIndicator()),
  );
}
