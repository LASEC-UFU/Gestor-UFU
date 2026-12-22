import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:gestor_ufu/data/services/ai_agent/agent_settings.dart';
import 'package:gestor_ufu/platform/services/key_value_store.dart';

/// Repositório de origem sincronizado antes do build (fast-forward apenas).
class OrqUpstream {
  const OrqUpstream({
    required this.path,
    this.remote = 'origin',
    this.branch = '',
  });

  /// Pasta do repositório, relativa ao projeto.
  final String path;
  final String remote;
  final String branch;

  Map<String, dynamic> toJson() => {
    'path': path,
    'remote': remote,
    'branch': branch,
  };

  factory OrqUpstream.fromJson(Map<String, dynamic> json) => OrqUpstream(
    path: '${json['path'] ?? ''}',
    remote: '${json['remote'] ?? 'origin'}',
    branch: '${json['branch'] ?? ''}',
  );
}

/// Conta extra de um agente CLI (port de `workerProfiles.js`): outra conta
/// do Claude Code (`CLAUDE_CONFIG_DIR`) ou do Codex (`CODEX_HOME` com
/// credenciais em arquivo na pasta da conta). A lista fica no banco
/// compartilhado e aparece no seletor da aba Agente e no Orquestrador; o
/// login é feito pelo CLI oficial em cada computador ([AgentAccount]).
class OrqProfile {
  const OrqProfile({
    required this.id,
    required this.provider,
    required this.name,
    this.maxParallel = 1,
  });

  final String id;

  /// `claude` ou `chatgpt` (Codex).
  final String provider;
  final String name;
  final int maxParallel;

  static const supported = {'claude', 'chatgpt'};

  AgentProvider get agentProvider => AgentProvider.values.firstWhere(
    (p) => p.name == provider,
    orElse: () => AgentProvider.claude,
  );

  /// A mesma conta vista pela aba Agente.
  AgentAccount get account =>
      AgentAccount(id: id, provider: agentProvider, name: name);

  /// Pasta do perfil (fica só neste computador).
  String get directory => AgentAccount.directoryFor(id);

  /// Variáveis que fazem o CLI usar a conta deste perfil.
  Map<String, String> get environment => account.environment;

  /// Cria a pasta; no Codex, guarda as credenciais em arquivo na pasta do
  /// perfil (opção documentada), separadas das demais contas.
  Future<void> prepare() => account.prepare();

  Map<String, dynamic> toJson() => {
    'id': id,
    'provider': provider,
    'name': name,
    'maxParallel': maxParallel,
  };

  factory OrqProfile.fromJson(Map<String, dynamic> json) => OrqProfile(
    id: '${json['id']}',
    provider: '${json['provider'] ?? 'claude'}',
    name: '${json['name'] ?? ''}',
    maxParallel: ((json['maxParallel'] as num?)?.toInt() ?? 1).clamp(1, 6),
  );
}

/// Configurações do Orquestrador. Ficam no banco compartilhado (iguais em
/// todos os computadores), exceto a pasta do projeto, guardada por
/// computador (`projectPaths[nome do computador]`).
class OrqSettings {
  OrqSettings({
    this.coordinator = AgentProvider.claude,
    Set<AgentProvider>? workers,
    this.defaultWorker = AgentProvider.claude,
    this.maxParallel = 2,
    this.maxAttempts = 3,
    this.workerAccess = AgentAccess.acceptEdits,
    Map<String, String>? projectPaths,
    this.buildCommand = '',
    this.buildArgs = '',
    this.buildDir = '',
    this.buildTimeoutMinutes = 20,
    List<OrqUpstream>? upstreams,
    this.aiMemory = true,
    List<OrqProfile>? profiles,
    this.coordinatorEffort = 'medium',
    this.coordinatorProfile = '',
  }) : workers = workers ?? AgentProvider.values.toSet(),
       projectPaths = projectPaths ?? {},
       upstreams = upstreams ?? [],
       profiles = profiles ?? [];

  static const key = 'orquestrador.config.v1';

  AgentProvider coordinator;

  /// Agentes que podem receber tarefas.
  Set<AgentProvider> workers;

  /// Usado quando o plano diz `auto`.
  AgentProvider defaultWorker;
  int maxParallel;
  int maxAttempts;

  /// Permissão dos trabalhadores (padrão: editar sem perguntar, dentro da
  /// worktree da tarefa).
  AgentAccess workerAccess;
  final Map<String, String> projectPaths;
  String buildCommand;
  String buildArgs;
  String buildDir;
  int buildTimeoutMinutes;
  List<OrqUpstream> upstreams;
  bool aiMemory;

  /// Contas extras dos agentes CLI.
  List<OrqProfile> profiles;

  /// Esforço do coordenador ('' = padrão da conta). Planejar raramente
  /// precisa de esforço alto; "medium" equilibra qualidade e tokens.
  String coordinatorEffort;

  /// Conta extra usada pelo coordenador ('' = conta padrão do provedor).
  String coordinatorProfile;

  OrqProfile? profile(String id) {
    for (final profile in profiles) {
      if (profile.id == id) return profile;
    }
    return null;
  }

  /// Todas as contas: a padrão de cada provedor e as extras, agrupadas.
  List<AgentAccount> get accounts => [
    for (final provider in AgentProvider.values) ...[
      AgentAccount.standard(provider),
      for (final profile in profiles)
        if (profile.agentProvider == provider &&
            OrqProfile.supported.contains(profile.provider))
          profile.account,
    ],
  ];

  AgentAccount? account(String id) {
    for (final account in accounts) {
      if (account.id == id) return account;
    }
    return null;
  }

  /// Conta do coordenador (volta à padrão se a extra foi removida).
  AgentAccount get coordinatorAccount {
    final extra = profile(coordinatorProfile);
    return extra != null && extra.agentProvider == coordinator
        ? extra.account
        : AgentAccount.standard(coordinator);
  }

  set coordinatorAccount(AgentAccount value) {
    coordinator = value.provider;
    coordinatorProfile = value.isDefault ? '' : value.id;
  }

  static String get machine => Platform.localHostname;

  static String get _localProjectPathFile {
    final base =
        Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path;
    return p.join(base, 'GestorUFU', 'orquestrador', 'project-path.txt');
  }

  /// Pasta do projeto neste computador.
  String get projectPath => projectPaths[machine] ?? '';
  set projectPath(String value) => projectPaths[machine] = value.trim();

  /// Pasta do projeto de cada computador: chave própria (mudar a pasta
  /// num computador não mexe na configuração compartilhada).
  static String projectKey(String machine) => 'orquestrador.projeto.$machine';

  static Future<OrqSettings> load([KeyValueStore? store]) async {
    final kv = store ?? KeyValueStore();
    await kv.reload();
    final settings = await _load(kv);
    final file = File(_localProjectPathFile);
    if (await file.exists()) {
      settings.projectPaths[machine] = (await file.readAsString()).trim();
    } else {
      // Migra o caminho local salvo pelas versões anteriores.
      final own = await kv.readString(projectKey(machine));
      if (own != null) {
        settings.projectPaths[machine] = own.trim();
        await _writeLocalProjectPath(own);
      }
    }
    return settings;
  }

  static Future<OrqSettings> _load(KeyValueStore kv) async {
    final raw = await kv.readJson(key);
    if (raw is! Map) return OrqSettings();
    AgentProvider provider(Object? value, AgentProvider fallback) =>
        AgentProvider.values.firstWhere(
          (p) => p.name == value,
          orElse: () => fallback,
        );
    final workers = <AgentProvider>{
      for (final w in raw['workers'] as List? ?? const [])
        ...AgentProvider.values.where((p) => p.name == w),
    };
    return OrqSettings(
      coordinator: provider(raw['coordinator'], AgentProvider.claude),
      workers: workers.isEmpty ? null : workers,
      defaultWorker: provider(raw['defaultWorker'], AgentProvider.claude),
      maxParallel: ((raw['maxParallel'] as num?)?.toInt() ?? 2).clamp(1, 8),
      maxAttempts: ((raw['maxAttempts'] as num?)?.toInt() ?? 3).clamp(1, 10),
      workerAccess: AgentAccess.values.firstWhere(
        (a) => a.name == raw['workerAccess'],
        orElse: () => AgentAccess.acceptEdits,
      ),
      projectPaths: {
        for (final e in (raw['projectPaths'] as Map? ?? const {}).entries)
          '${e.key}': '${e.value}',
      },
      buildCommand: '${raw['buildCommand'] ?? ''}',
      buildArgs: '${raw['buildArgs'] ?? ''}',
      buildDir: '${raw['buildDir'] ?? ''}',
      buildTimeoutMinutes: ((raw['buildTimeoutMinutes'] as num?)?.toInt() ?? 20)
          .clamp(1, 240),
      upstreams: [
        for (final u in raw['upstreams'] as List? ?? const [])
          if (u is Map) OrqUpstream.fromJson(Map<String, dynamic>.from(u)),
      ],
      aiMemory: raw['aiMemory'] != false,
      coordinatorEffort: '${raw['coordinatorEffort'] ?? 'medium'}',
      coordinatorProfile: '${raw['coordinatorProfile'] ?? ''}',
      profiles: [
        for (final item in raw['profiles'] as List? ?? const [])
          if (item is Map) OrqProfile.fromJson(Map<String, dynamic>.from(item)),
      ],
    );
  }

  Future<void> save([KeyValueStore? store]) async {
    final kv = store ?? KeyValueStore();
    await _writeLocalProjectPath(projectPath);
    await kv.reload();
    final shared = await _load(kv);
    // Só lê o mapa antigo; a pasta deste computador fica na própria chave.
    projectPaths
      ..clear()
      ..addAll({...shared.projectPaths, machine: projectPath});
    await _saveShared(kv, shared.projectPaths);
  }

  static Future<void> _writeLocalProjectPath(String value) async {
    final file = File(_localProjectPathFile);
    await file.parent.create(recursive: true);
    await file.writeAsString(value.trim(), flush: true);
  }

  Future<void> _saveShared(KeyValueStore kv, Map<String, String> legacy) =>
      kv.writeJson(key, {
        'coordinator': coordinator.name,
        'workers': [for (final w in workers) w.name],
        'defaultWorker': defaultWorker.name,
        'maxParallel': maxParallel,
        'maxAttempts': maxAttempts,
        'workerAccess': workerAccess.name,
        'projectPaths': legacy,
        'buildCommand': buildCommand,
        'buildArgs': buildArgs,
        'buildDir': buildDir,
        'buildTimeoutMinutes': buildTimeoutMinutes,
        'upstreams': [for (final u in upstreams) u.toJson()],
        'aiMemory': aiMemory,
        'profiles': [for (final profile in profiles) profile.toJson()],
        'coordinatorEffort': coordinatorEffort,
        'coordinatorProfile': coordinatorProfile,
      });
}
