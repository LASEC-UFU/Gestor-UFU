import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:gestor_ufu/data/services/ai_agent/agent_backends.dart';
import 'package:gestor_ufu/data/services/ai_agent/agent_data_host.dart';
import 'package:gestor_ufu/data/services/ai_agent/agent_mcp_server.dart';
import 'package:gestor_ufu/data/services/ai_agent/agent_settings.dart';
import 'package:gestor_ufu/data/services/ai_agent/agent_skills.dart';
import 'package:gestor_ufu/platform/command/module_command.dart';
import 'package:gestor_ufu/platform/module/module_registry.dart';
import 'package:gestor_ufu/data/services/ai_agent/agent_history.dart';
import 'package:gestor_ufu/data/services/ai_agent/agent_conversation_store.dart';
import 'package:gestor_ufu/data/services/shared_preferences_sync_service.dart';
import 'package:gestor_ufu/platform/services/session_lease.dart';
import 'package:gestor_remote_core/pairing.dart';

class RemoteAgentService {
  RemoteAgentService({AgentConversationStore? conversations, File? stateFile})
    : _conversations = conversations ?? AgentConversationStore.instance,
      _customStateFile = stateFile;
  final AgentConversationStore _conversations;
  final File? _customStateFile;
  final _lease = SessionLease(
    SharedPreferencesSyncService.configuredFolderPath,
  );
  AgentConversation? _conversation;
  bool _changing = false;
  String? _pendingContext;
  String? get conversationId => _conversation?.id;
  Future<List<Map<String, Object?>>> conversations() =>
      _conversations.summaries();
  Map<String, Object?> get conversationView => {
    'id': conversationId,
    'title': _conversation?.title ?? 'Nova conversa',
    'provider': _remoteProvider?.name,
    'messages': history,
  };
  Future<Map<String, Object?>> openConversation(String? id) async {
    if (_busy || _changing)
      throw AgentException(
        'Aguarde o agente concluir antes de trocar de conversa.',
      );
    _changing = true;
    try {
      final loaded = id == null ? null : await _conversations.load(id);
      if (id != null && loaded == null)
        throw AgentException('Conversa não encontrada neste computador.');
      await _backend?.dispose();
      await _mcp?.stop();
      _backend = null;
      _mcp = null;
      _conversation = loaded;
      _savedBackendState = loaded?.state ?? {};
      _pendingContext = null;
      _remoteProvider = loaded == null
          ? _remoteProvider
          : AgentProvider.values.firstWhere((p) => p.name == loaded.provider);
      _replaceHistory(loaded);
      _stateLoaded = true;
      await _persistState(saveConversation: false);
      return conversationView;
    } finally {
      _changing = false;
    }
  }

  static List<Map<String, Object?>> displayMessages(
    AgentConversation? conversation,
  ) => [
    if (conversation != null)
      for (final entry in conversation.entries)
        if ({
          AgentEntryKind.user,
          AgentEntryKind.agent,
          AgentEntryKind.error,
          AgentEntryKind.tool,
          AgentEntryKind.thought,
          AgentEntryKind.info,
        }.contains(entry.kind))
          {
            'role': entry.kind == AgentEntryKind.user
                ? 'user'
                : entry.kind == AgentEntryKind.agent
                ? 'assistant'
                : entry.kind == AgentEntryKind.tool
                ? 'tool'
                : entry.kind == AgentEntryKind.thought
                ? 'thought'
                : entry.kind == AgentEntryKind.info
                ? 'info'
                : 'error',
            'text': entry.text,
            'running': entry.running,
            if (entry.kind == AgentEntryKind.tool) ...{
              'name': entry.toolName,
              'input': entry.toolInput,
              'result': entry.toolResult,
              'isError': entry.toolError,
            },
            'time': entry.time.toUtc().toIso8601String(),
          },
  ];

  void _replaceHistory(AgentConversation? conversation) {
    _history
      ..clear()
      ..addAll(displayMessages(conversation));
  }

  Future<Map<String, Object?>> snapshot(String id, {String? revision}) async {
    final view = await _conversations.view(id);
    if (view == null)
      throw AgentException('Conversa inexistente neste computador.');
    return {
      'id': id,
      'title': view.title,
      'revision': view.revision,
      'busy': _conversations.isActive(id),
      'unchanged': revision == view.revision,
      if (revision != view.revision) 'messages': displayMessages(view),
    };
  }

  Future<List<Map<String, Object?>>> messageHistory() async {
    if (!_stateLoaded) await _loadState();
    if (!_busy && !_changing && _conversation != null) {
      final latest = await _conversations.load(_conversation!.id);
      if (latest != null && latest.revision != _conversation!.revision) {
        await openConversation(latest.id);
      }
    }
    return history;
  }

  AgentBackend? _backend;
  AgentMcpServer? _mcp;
  final _approvals = <String, _RemoteApproval>{};
  bool _busy = false;
  bool _cancelRequested = false;
  bool _stateLoaded = false;
  AgentProvider? _remoteProvider;
  String? _lastError;
  final _history = <Map<String, Object?>>[];
  Map<String, dynamic> _savedBackendState = const {};
  File get _stateFile =>
      _customStateFile ??
      File(
        p.join(
          Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path,
          'GestorUFU',
          'RemoteFiles',
          'agent-state.json',
        ),
      );
  Future<void> Function(Map<String, Object?> event)? onEvent;
  bool get busy => _busy || _changing;
  bool get canAcceptMessage =>
      !busy &&
      (_conversation == null ||
          !_conversations.heldByOther(_conversation!.id, 'remote'));
  Future<Map<String, Object?>> configuration() async {
    if (!_stateLoaded) await _loadState();
    final settings = await AgentSettings.load();
    return {
      'provider': (_remoteProvider ?? settings.provider).name,
      'conversationId': conversationId,
      'conversationTitle': _conversation?.title,
      'conversationHistory': true,
      'providers': [
        for (final provider in AgentProvider.values)
          {
            'id': provider.name,
            'label': provider.label,
            'mode': settings.modeFor(provider).name,
          },
      ],
    };
  }

  Future<void> selectProvider(String id) async {
    if (_busy || _changing) {
      throw AgentException('Aguarde a tarefa atual antes de trocar de agente.');
    }
    final provider = AgentProvider.values.where((item) => item.name == id);
    if (provider.isEmpty) throw AgentException('Agente desconhecido: $id.');
    if (!_stateLoaded) await _loadState();
    if ((_remoteProvider ?? (await AgentSettings.load()).provider) ==
        provider.first) {
      return;
    }
    await _backend?.dispose();
    await _mcp?.stop();
    _backend = null;
    _mcp = null;
    _savedBackendState = const {};
    _conversation = null;
    _history.clear();
    _remoteProvider = provider.first;
    await _persistState();
  }

  String? get lastError => _lastError;
  Future<String> Function(String commandId, Map<String, dynamic> input)?
  executeCommand;
  static const _gestorTools = <String>{
    'get_app_context',
    'list_modules',
    'get_skill',
    'list_keys',
    'read_key',
    'patch_json',
    'write_key',
    'delete_key',
    'list_commands',
    'run_command',
    'list_templates',
    'create_template',
    'workflow_start',
    'workflow_checkpoint',
    'workflow_request_user',
    'workflow_get',
    'workflow_list',
    'workflow_finish',
  };

  Future<void> _connect() async {
    if (_backend != null) return;
    if (!_stateLoaded) await _loadState();
    final settings = await AgentSettings.load();
    final provider = _conversation == null
        ? (_remoteProvider ?? settings.provider)
        : AgentProvider.values.firstWhere(
            (item) => item.name == _conversation!.provider,
          );
    _remoteProvider = provider;
    // A conta selecionada na aba Agente, se for deste provedor.
    final account = _conversation != null
        ? AgentAccount(id: _conversation!.effectiveAccount, provider: provider)
        : provider == settings.provider
        ? settings.selectedAccount
        : AgentAccount.standard(provider);
    final mode = settings.modeOf(account.id);
    final model = settings.modelOf(account.id, provider, mode);
    AgentBackend backend;
    if (mode == AgentAuthMode.apiKey) {
      final key = await AgentSettings.readAccountApiKey(account.id);
      if (key == null) {
        throw AgentException(
          'O provedor do Agente ainda não tem uma chave de API configurada no Windows.',
        );
      }
      Future<String> caller(String name, Map<String, dynamic> input) =>
          _callTool(name, input, settings);
      backend = switch (provider) {
        AgentProvider.claude => ClaudeApiBackend(
          apiKey: key,
          model: model,
          callTool: caller,
        ),
        AgentProvider.chatgpt => OpenAiApiBackend(
          apiKey: key,
          model: model,
          callTool: caller,
        ),
        AgentProvider.gemini => GeminiApiBackend(
          apiKey: key,
          model: model,
          callTool: caller,
        ),
        AgentProvider.copilot => throw AgentException(
          'O Copilot requer autenticação pelo CLI, não chave de API.',
        ),
      };
    } else {
      final mcp = AgentMcpServer(
        (name, input) => _callTool(name, input, settings),
        toolFilter: _gestorTools,
        onPermission: (tool, input) => _requestApproval(tool, input),
      );
      await mcp.start();
      _mcp = mcp;
      backend = switch (provider) {
        AgentProvider.claude => ClaudeCliBackend(
          mcp: mcp,
          configuredPath: settings.cliPathFor(provider),
          model: model,
        ),
        AgentProvider.chatgpt => CodexCliBackend(
          mcp: mcp,
          configuredPath: settings.cliPathFor(provider),
          model: model,
        ),
        AgentProvider.gemini => GeminiCliBackend(
          mcp: mcp,
          configuredPath: settings.cliPathFor(provider),
          model: model,
        ),
        AgentProvider.copilot => CopilotCliBackend(
          mcp: mcp,
          configuredPath: settings.cliPathFor(provider),
          model: model,
        ),
      };
    }
    backend
      ..access = AgentAccess.gestor
      ..allowNativeTools = false
      ..toolFilter = _gestorTools
      ..profileEnvironment = account.environment
      ..effort = settings.effort
      ..systemPrompt = AgentSkills.systemPrompt(
        _conversation?.skill ?? AgentSkills.general,
      );
    final conversation = _conversation;
    var native = _savedBackendState.isNotEmpty;
    if (conversation != null) {
      native = conversation.canRestoreNative(
        currentMode: mode.name,
        currentAccount: account.id,
        currentMachine: Platform.localHostname,
      );
      if (native && backend is CliAgentBackend) {
        final session = conversation.state['sessionId'];
        native =
            (conversation.state['machine'] == null ||
                conversation.state['machine'] == Platform.localHostname) &&
            session is String &&
            await backend.canResume(session);
      }
      if (!native && conversation.hasMessages) {
        _pendingContext =
            '<historico_da_conversa>\n${conversation.transcript()}\n</historico_da_conversa>\n\n';
      }
    }
    if (native) backend.restoreState(_savedBackendState);
    _backend = backend;
  }

  Future<bool> send(String text) async {
    if (text.trim().isEmpty) {
      throw AgentException('Diga ou escreva uma solicitação.');
    }
    if (_busy || _changing) {
      throw AgentException(
        'O Agente já está atendendo outra solicitação neste celular.',
      );
    }
    _busy = true;
    _cancelRequested = false;
    _lastError = null;
    String? lockedId;
    Timer? liveTimer;
    var savedFinal = false;
    try {
      if (!_stateLoaded) await _loadState();
      if (_conversation == null) {
        final settings = await AgentSettings.load();
        final provider = _remoteProvider ?? settings.provider;
        final account = provider == settings.provider
            ? settings.selectedAccount
            : AgentAccount.standard(provider);
        _conversation = AgentConversation(
          id: newDeviceId(),
          provider: provider.name,
          mode: settings.modeOf(account.id).name,
          account: account.id,
          entries: [
            for (final item in _history)
              AgentEntry(
                item['role'] == 'user'
                    ? AgentEntryKind.user
                    : AgentEntryKind.agent,
                '${item['text'] ?? ''}',
              ),
          ],
        );
      }
      final conversation = _conversation!;
      if (!_conversations.acquire(conversation.id, 'remote')) {
        throw AgentException(
          'Esta conversa está respondendo no computador. Aguarde a conclusão.',
        );
      }
      lockedId = conversation.id;
      final elsewhere = await _lease.openElsewhere('agente', conversation.id);
      if (elsewhere != null)
        throw AgentException(
          'Esta conversa está aberta em ${elsewhere.machine}. Libere-a lá antes de continuar.',
        );
      await _lease.take(
        'agente',
        conversation.id,
        onLost: (_) => unawaited(cancel()),
      );
      final latest = await _conversations.load(conversation.id);
      if (latest != null && latest.revision != conversation.revision) {
        await _backend?.dispose();
        await _mcp?.stop();
        _backend = null;
        _mcp = null;
        _conversation = latest;
        _savedBackendState = latest.state;
        _replaceHistory(latest);
      }
      await _connect();
      if (_cancelRequested) return false;
      final output = StringBuffer();
      _history.add({
        'role': 'user',
        'text': text.trim(),
        'time': DateTime.now().toUtc().toIso8601String(),
      });
      final current = _conversation!;
      if (current.title.isEmpty)
        current.title = text
            .trim()
            .split('\n')
            .first
            .substring(0, text.trim().split('\n').first.length.clamp(0, 100));
      current.entries.add(AgentEntry(AgentEntryKind.user, text.trim()));
      await _persistState();
      DateTime? thinkingSince;
      AgentEntry? openText;
      void flushThinking() {
        final started = thinkingSince;
        thinkingSince = null;
        if (started != null) {
          final seconds = DateTime.now().difference(started).inSeconds;
          if (seconds >= 1)
            current.entries.add(AgentEntry(AgentEntryKind.thought, '$seconds'));
        }
      }

      void publish() => _conversations.publish(
        current,
        'remote',
        thinking: thinkingSince != null,
      );
      publish();
      liveTimer = Timer.periodic(const Duration(seconds: 1), (_) => publish());
      final prompt = '${_pendingContext ?? ''}${text.trim()}';
      _pendingContext = null;
      await _backend!.send(prompt, const [], (event) {
        switch (event) {
          case AgentTextEvent(:final text):
            flushThinking();
            final entry = openText ??= AgentEntry(
              AgentEntryKind.agent,
              '',
              running: true,
            );
            if (!current.entries.contains(entry)) current.entries.add(entry);
            entry.buffer
              ..clear()
              ..write(text);
            output
              ..clear()
              ..write(text);
            unawaited(
              onEvent?.call({
                'type': 'agent_text',
                'text': text,
                'final': true,
              }),
            );
          case AgentTextDeltaEvent(:final text):
            flushThinking();
            final entry = openText ??= AgentEntry(
              AgentEntryKind.agent,
              '',
              running: true,
            );
            if (!current.entries.contains(entry)) current.entries.add(entry);
            entry.buffer.write(text);
            output.write(text);
            unawaited(
              onEvent?.call({
                'type': 'agent_text',
                'text': text,
                'final': false,
              }),
            );
          case AgentToolEvent(:final id, :final name, :final input):
            flushThinking();
            openText?.running = false;
            openText = null;
            _history.add({
              'role': 'tool',
              'text': id,
              'name': name,
              'input': input,
            });
            current.entries.add(
              AgentEntry(
                AgentEntryKind.tool,
                id,
                toolName: name,
                toolInput: input,
                running: true,
              ),
            );
            unawaited(
              onEvent?.call({
                'type': 'agent_tool',
                'id': id,
                'name': name,
                'input': input,
              }),
            );
          case AgentToolResultEvent(:final id, :final result, :final isError):
            for (final item in _history.reversed) {
              if (item['role'] == 'tool' && item['text'] == id) {
                item['result'] = result;
                item['isError'] = isError;
                break;
              }
            }
            for (final entry in current.entries.reversed) {
              if (entry.kind == AgentEntryKind.tool && entry.text == id) {
                entry
                  ..toolResult = result
                  ..toolError = isError
                  ..running = false;
                break;
              }
            }
            unawaited(
              onEvent?.call({
                'type': 'agent_tool_result',
                'id': id,
                'result': result,
                'isError': isError,
              }),
            );
          case AgentThinkingEvent():
            thinkingSince ??= DateTime.now();
            unawaited(
              onEvent?.call({'type': 'agent_status', 'status': 'thinking'}),
            );
          case AgentInfoEvent(:final text):
            current.entries.add(AgentEntry(AgentEntryKind.info, text));
            unawaited(onEvent?.call({'type': 'agent_status', 'status': text}));
          case AgentTextBreakEvent():
            openText?.running = false;
            openText = null;
            output.writeln();
        }
      });
      if (_cancelRequested) return false;
      if (output.isEmpty) {
        throw AgentException('O agente não devolveu resposta.');
      }
      flushThinking();
      openText?.running = false;
      _replaceHistory(current);
      await _persistState();
      savedFinal = true;
      return true;
    } catch (error) {
      if (_cancelRequested) return false;
      _lastError = '$error';
      rethrow;
    } finally {
      liveTimer?.cancel();
      if (liveTimer != null && !savedFinal && _conversation != null) {
        // Preserve the text already received even when cancelled/disconnected.
        // The read-only mirror must not revert a partial answer to user-only.
        for (final entry in _conversation!.entries) {
          entry.running = false;
        }
        if (_lastError != null)
          _conversation!.entries.add(
            AgentEntry(AgentEntryKind.error, _lastError!),
          );
        _replaceHistory(_conversation);
        try {
          await _persistState();
        } catch (_) {
          _lastError ??= 'Não foi possível salvar a resposta parcial.';
        }
      }
      if (lockedId != null) {
        _conversations.release(lockedId, 'remote');
        await _lease.release('agente', lockedId);
      }
      _busy = false;
      _cancelRequested = false;
    }
  }

  Future<bool> cancel() async {
    if (!_busy) return false;
    _cancelRequested = true;
    for (final item in _approvals.values) {
      if (!item.completer.isCompleted) item.completer.complete(false);
    }
    try {
      await _backend?.cancel();
    } catch (error) {
      _cancelRequested = false;
      _lastError = 'Não foi possível interromper o agente: $error';
      rethrow;
    }
    return true;
  }

  List<Map<String, Object?>> get history => List.unmodifiable(_history);

  Future<void> _loadState() async {
    try {
      if (!await _stateFile.exists()) return;
      final data = Map<String, dynamic>.from(
        jsonDecode(await _stateFile.readAsString()) as Map,
      );
      final id = data['conversationId'] as String?;
      if (id != null) {
        final loaded = await _conversations.load(id);
        if (loaded != null) {
          _conversation = loaded;
          _savedBackendState = loaded.state;
        }
      }
      if (_conversation == null)
        _savedBackendState = Map<String, dynamic>.from(
          data['backend'] as Map? ?? const {},
        );
      final providerId = data['provider'] as String?;
      _remoteProvider = null;
      for (final provider in AgentProvider.values) {
        if (provider.name == providerId) _remoteProvider = provider;
      }
      _history
        ..clear()
        ..addAll(
          (data['history'] as List? ?? const []).whereType<Map>().map(
            (e) => Map<String, Object?>.from(e),
          ),
        );
      if (_conversation != null) _replaceHistory(_conversation);
    } catch (_) {
      _history.clear();
      _savedBackendState = const {};
    } finally {
      _stateLoaded = true;
    }
  }

  Future<void> _persistState({bool saveConversation = true}) async {
    final conversation = _conversation;
    if (saveConversation && conversation != null && conversation.hasMessages) {
      conversation.updatedAt = DateTime.now();
      conversation.state = {
        ...(_backend?.saveState() ?? _savedBackendState),
        'machine': Platform.localHostname,
      };
      await _conversations.save(conversation, owner: 'remote');
    }
    try {
      await _stateFile.parent.create(recursive: true);
      final temporary = File('${_stateFile.path}.tmp');
      await temporary.writeAsString(
        jsonEncode({
          'history': _history,
          'conversationId': conversationId,
          if (_remoteProvider != null) 'provider': _remoteProvider!.name,
          'backend': _backend?.saveState() ?? _savedBackendState,
        }),
        flush: true,
      );
      if (await _stateFile.exists()) await _stateFile.delete();
      await temporary.rename(_stateFile.path);
    } catch (_) {}
  }

  Future<String> _callTool(
    String name,
    Map<String, dynamic> input,
    AgentSettings settings,
  ) async {
    if (!_gestorTools.contains(name)) {
      return jsonEncode({
        'error': 'Ferramenta não permitida na conexão remota.',
      });
    }
    if (name == 'list_commands') {
      final moduleId = '${input['module'] ?? ''}'.trim();
      return jsonEncode({
        'commands': [
          for (final module in ModuleRegistry.instance.modules)
            if (moduleId.isEmpty || module.id == moduleId)
              for (final command in module.commands)
                if (command.remoteEnabled)
                  {
                    'id': command.id,
                    'module': module.id,
                    'title': command.title,
                    'description': command.description,
                    'input': command.remoteInputSchema ?? command.inputSchema,
                    if (command.approval == CommandApproval.required)
                      'requires_approval': true,
                  },
        ],
      });
    }
    if (name == 'run_command') {
      final command = ModuleRegistry.instance.commandById(
        '${input['command'] ?? ''}',
      );
      if (command != null && !command.remoteEnabled) {
        return jsonEncode({
          'error':
              'Esta ação só navega uma tela do computador; use a operação equivalente do app móvel.',
        });
      }
      if (command?.approval == CommandApproval.required &&
          !await _requestApproval(
            'Comando: ${command!.title}',
            Map<String, dynamic>.from(input['input'] as Map? ?? const {}),
          )) {
        return jsonEncode({
          'error': 'Ação não aprovada pelo usuário no celular.',
        });
      }
      if (command != null && executeCommand != null) {
        return executeCommand!(
          command.id,
          Map<String, dynamic>.from(input['input'] as Map? ?? const {}),
        );
      }
    }
    return AgentDataHost.instance.runTool(name, input);
  }

  Future<bool> _requestApproval(String tool, Map<String, dynamic> input) async {
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final approval = _RemoteApproval(id, tool, input);
    _approvals[id] = approval;
    await onEvent?.call({
      'type': 'approval_required',
      'id': id,
      'tool': tool,
      'input': input,
    });
    try {
      return await approval.completer.future.timeout(
        const Duration(minutes: 5),
        onTimeout: () => false,
      );
    } finally {
      _approvals.remove(id);
    }
  }

  List<Map<String, Object?>> get pendingApprovals => [
    for (final a in _approvals.values) a.toJson(),
  ];

  bool answer(String id, bool approved) {
    final item = _approvals[id];
    if (item == null || item.completer.isCompleted) return false;
    item.completer.complete(approved);
    return true;
  }

  Future<void> dispose() async {
    _cancelRequested = true;
    for (final item in _approvals.values) {
      if (!item.completer.isCompleted) item.completer.complete(false);
    }
    await _backend?.dispose();
    await _mcp?.stop();
    _backend = null;
    _mcp = null;
    _busy = false;
    _cancelRequested = false;
  }
}

class _RemoteApproval {
  _RemoteApproval(this.id, this.tool, this.input);
  final String id;
  final String tool;
  final Map<String, dynamic> input;
  final completer = Completer<bool>();
  Map<String, Object?> toJson() => {'id': id, 'tool': tool, 'input': input};
}
