import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:webview_windows/webview_windows.dart';
import 'package:gestor_ufu/platform/services/key_value_store.dart';
import 'package:gestor_ufu/platform/shell/module_scaffold.dart';
import 'package:gestor_ufu/platform/ui/leitor_comentado/webview_local.dart';
import '../data/contas_import.dart';
import '../data/contas_statement_import.dart';
import '../data/contas_bootstrap.dart';
import '../application/contas_commands.dart';
import '../application/contas_panel_document.dart';
import '../application/contas_cell_clipboard.dart';
import '../application/contas_view_state.dart';
import '../widgets/contas_pointer_bridge.dart';
import '../widgets/contas_header_controls.dart';

class ContasPage extends StatefulWidget {
  const ContasPage({
    super.key,
    required this.store,
    this.viewStore,
    this.bootstrapDirectory,
  });
  final KeyValueStore store;
  final ContasViewStore? viewStore;
  final String? bootstrapDirectory;
  @override
  State<ContasPage> createState() => _ContasPageState();
}

class _ContasPageState extends State<ContasPage> {
  final controller = WebviewController();
  StreamSubscription<dynamic>? messages;
  Future<void> writing = Future.value();
  Future<void> clipboardAccess = Future.value();
  Object? savedViews;
  late final viewStore = widget.viewStore ?? ContasViewStore();
  bool initialized = false;
  bool structureEditing = false;
  bool workspaceActionsVisible = true;
  String? error;
  Timer? cardMoveFrame;
  String? pendingCardMove;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleZoomKey);
    unawaited(_initialize());
  }

  bool _handleZoomKey(KeyEvent event) {
    if (!initialized || !mounted || ModalRoute.of(context)?.isCurrent != true) {
      return false;
    }
    final action = ContasPointerBridge.zoomAction(event);
    if (action == null) return false;
    _toolbarAction(action);
    return true;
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
      await controller.loadStringContent(
        await ContasPanelDocument.editor(nativeToolbar: true),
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

  void _sendMouse(String phase, Offset position, Size viewport) {
    final payload = jsonEncode({
      'phase': phase,
      'x': position.dx,
      'y': position.dy,
      'width': viewport.width,
      'height': viewport.height,
    });
    void send(String payload) => unawaited(
      _script('window.contasCardPointer?.($payload)').catchError((Object _) {}),
    );
    if (phase == 'move') {
      pendingCardMove = payload;
      cardMoveFrame ??= Timer(const Duration(milliseconds: 12), () {
        cardMoveFrame = null;
        final pending = pendingCardMove;
        if (pending != null) send(pending);
      });
      return;
    }
    _cancelPendingCardMove();
    send(payload);
  }

  void _cancelPendingCardMove() {
    cardMoveFrame?.cancel();
    cardMoveFrame = null;
    pendingCardMove = null;
  }

  void _toolbarAction(String action, [String? query]) {
    final args = [action, query].map(jsonEncode).join(', ');
    unawaited(
      _script(
        'window.runContasToolbarAction?.($args)',
      ).catchError((Object _) {}),
    );
  }

  bool _sendWheel(PointerScrollEvent event, Size viewport) {
    if (!viewport.isFinite || viewport.isEmpty) return false;
    final payload = ContasPointerBridge.wheelPayload(event, viewport);
    if (payload['metaKey'] == true) return false;
    unawaited(
      _script(
        'window.contasWheel?.(${jsonEncode(payload)})',
      ).catchError((Object _) {}),
    );
    return true;
  }

  IconButton _command(IconData icon, String tooltip, String action) =>
      IconButton(
        icon: Icon(icon),
        tooltip: tooltip,
        onPressed: initialized ? () => _toolbarAction(action) : null,
      );

  void _changeStructureMode(bool editing) {
    if (!editing) _cancelPendingCardMove();
    setState(() => structureEditing = editing);
    _toolbarAction(editing ? 'editMode' : 'viewMode');
  }

  Future<void> _message(dynamic event) async {
    if (event is! Map) return;
    try {
      switch (event['type']) {
        case 'workspaceControls':
          final visible = (event['data'] as Map?)?['visible'];
          if (mounted &&
              visible is bool &&
              visible != workspaceActionsVisible) {
            setState(() => workspaceActionsVisible = visible);
          }
        case 'structureMode':
          final editing = (event['data'] as Map?)?['editing'];
          if (mounted && editing is bool && editing != structureEditing) {
            if (!editing) _cancelPendingCardMove();
            setState(() => structureEditing = editing);
          }
        case 'ready':
          final info = await PackageInfo.fromPlatform();
          await _script(
            'window.setContasAppVersion?.(${jsonEncode(info.version)},${jsonEncode(info.buildNumber)})',
          );
          await _script(
            'window.contasNativePointerBridge = true; window.contasNativeClipboardBridge = true',
          );
          await widget.store.reload();
          final saved = await ContasBootstrap.load(
            read: () => widget.store.readJson(contasStorageKey),
            save: (data) => widget.store.writeJson(contasStorageKey, data),
            localDirectory: widget.bootstrapDirectory,
          );
          savedViews = await viewStore.read();
          ContasViewState.apply(saved, savedViews);
          if (saved != null) await _script('loadBook(${jsonEncode(saved)})');
        case 'clipboardWrite':
          final text = (event['data'] as Map?)?['text'];
          if (text is! String || text.length > 2000000) return;
          final block = (event['data'] as Map?)?['block'];
          clipboardAccess = clipboardAccess.catchError((Object _) {}).then((
            _,
          ) async {
            await Clipboard.setData(ClipboardData(text: text));
            ContasCellClipboard.shared.remember(text, block);
          });
          await clipboardAccess;
        case 'clipboardRead':
          final id = (event['data'] as Map?)?['id'];
          if (id is! String) return;
          clipboardAccess = clipboardAccess.catchError((Object _) {}).then((
            _,
          ) async {
            final data = await Clipboard.getData(Clipboard.kTextPlain);
            final text = data?.text ?? '';
            await _script(
              'window.receiveContasClipboard(${jsonEncode({'id': id, 'text': text, 'block': ContasCellClipboard.shared.read(text)})})',
            );
          });
          await clipboardAccess;
        case 'saveView':
          final change = event['data'];
          writing = writing.catchError((Object _) {}).then((_) async {
            final next = ContasViewState.update(savedViews, change);
            if (jsonEncode(next) == jsonEncode(savedViews)) return;
            await viewStore.write(next);
            savedViews = next;
          });
          await writing;
        case 'save':
          // Each WebView message is already an isolated decoded snapshot.
          // Avoid encoding and decoding the whole workbook again on the UI thread.
          final data = event['data'];
          writing = writing.catchError((Object _) {}).then((_) async {
            await widget.store.writeJson(contasStorageKey, data);
            await viewStore.clear();
            savedViews = null;
          });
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
          await viewStore.clear();
          savedViews = null;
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
    HardwareKeyboard.instance.removeHandler(_handleZoomKey);
    _cancelPendingCardMove();
    unawaited(messages?.cancel());
    unawaited(controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ModuleScaffold(
    moduleId: 'contas',
    title: 'Contas Pessoais',
    subtitle: 'Gerencie suas informações financeiras e pessoais',
    titleIcon: const ContasWalletIcon(),
    actionsMaxWidthFactor: 0.7,
    maxWidth: double.infinity,
    showTerm: false,
    actions: [
      ContasHeaderModes(
        editing: structureEditing,
        onChanged: initialized ? _changeStructureMode : null,
      ),
      ContasActionsToggle(
        visible: workspaceActionsVisible,
        onPressed: initialized
            ? () => _toolbarAction('toggleWorkspaceActions')
            : null,
      ),
      _command(
        Icons.file_download_outlined,
        'Importar extrato',
        'statementsButton',
      ),
      _command(
        Icons.format_paint_outlined,
        'Editar e formatar',
        'inspectorButton',
      ),
      _command(Icons.folder_outlined, 'Arquivo e ajustes', 'toolsButton'),
      SizedBox(
        width: 190,
        child: TextField(
          enabled: initialized,
          decoration: const InputDecoration(
            hintText: 'Buscar em Contas pessoais',
            isDense: true,
            prefixIcon: Icon(Icons.search, size: 19),
          ),
          onSubmitted: (text) => _toolbarAction('find', text),
        ),
      ),
    ],
    body: error != null
        ? Center(child: SelectableText(error!))
        : initialized
        ? LayoutBuilder(
            builder: (context, constraints) => ContasPointerBridge(
              onDoubleTap: (position, viewport) =>
                  unawaited(_openEditorAt(position, viewport)),
              onMouse: structureEditing ? _sendMouse : null,
              child: Webview(
                controller,
                onPointerScroll: (event) =>
                    _sendWheel(event, constraints.biggest),
              ),
            ),
          )
        : const Center(child: CircularProgressIndicator()),
  );
}
