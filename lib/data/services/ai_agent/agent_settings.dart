import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as paths;

enum AgentProvider { claude, chatgpt, gemini, copilot }

enum AgentAuthMode { cli, apiKey }

/// Modos de permissão (os mesmos da extensão do VS Code) e o modo extra
/// "Só o Gestor", que limita o agente às ferramentas do banco.
enum AgentAccess {
  manual,
  acceptEdits,
  plan,
  auto,
  bypass,
  gestor;

  String get label => switch (this) {
    AgentAccess.manual => 'Manual',
    AgentAccess.acceptEdits => 'Editar automaticamente',
    AgentAccess.plan => 'Planejar',
    AgentAccess.auto => 'Automático',
    AgentAccess.bypass => 'Ignorar permissões',
    AgentAccess.gestor => 'Só o Gestor',
  };

  String get description => switch (this) {
    AgentAccess.manual => 'O agente pede aprovação antes de cada edição',
    AgentAccess.acceptEdits => 'O agente edita arquivos sem perguntar',
    AgentAccess.plan => 'O agente explora e apresenta um plano antes de editar',
    AgentAccess.auto =>
      'O agente aprova ações que passam numa verificação de segurança e '
          'pausa nas arriscadas',
    AgentAccess.bypass =>
      'O agente não pede aprovação nem para comandos potencialmente '
          'perigosos',
    AgentAccess.gestor =>
      'Somente ler e alterar os dados do Gestor UFU (com desfazer)',
  };

  /// Valor de `--permission-mode` do Claude Code.
  String get claudeMode => switch (this) {
    AgentAccess.manual || AgentAccess.gestor => 'default',
    AgentAccess.acceptEdits => 'acceptEdits',
    AgentAccess.plan => 'plan',
    AgentAccess.auto => 'auto',
    AgentAccess.bypass => 'bypassPermissions',
  };
}

extension AgentProviderLabel on AgentProvider {
  String get label => switch (this) {
    AgentProvider.claude => 'Claude',
    AgentProvider.chatgpt => 'ChatGPT',
    AgentProvider.gemini => 'Gemini',
    AgentProvider.copilot => 'GitHub Copilot',
  };

  /// Nome do executável do CLI oficial que usa a assinatura do usuário.
  String get cliName => switch (this) {
    AgentProvider.claude => 'claude',
    AgentProvider.chatgpt => 'codex',
    AgentProvider.gemini => 'gemini',
    AgentProvider.copilot => 'copilot',
  };

  String get cliProductName => switch (this) {
    AgentProvider.claude => 'Claude Code',
    AgentProvider.chatgpt => 'Codex',
    AgentProvider.gemini => 'Gemini CLI',
    AgentProvider.copilot => 'GitHub Copilot CLI',
  };

  String get npmPackage => switch (this) {
    AgentProvider.claude => '@anthropic-ai/claude-code',
    AgentProvider.chatgpt => '@openai/codex',
    AgentProvider.gemini => '@google/gemini-cli',
    AgentProvider.copilot => '@github/copilot',
  };

  /// Argumentos que abrem o fluxo de login do CLI num terminal.
  List<String> get loginArgs => switch (this) {
    AgentProvider.claude => const ['auth', 'login', '--claudeai'],
    AgentProvider.chatgpt => const ['login'],
    AgentProvider.gemini => const [],
    AgentProvider.copilot => const ['login'],
  };

  String get loginHint => switch (this) {
    AgentProvider.claude =>
      'Um terminal foi aberto com o Claude Code. Digite /login, entre com '
          'sua conta Claude (Pro/Max) e feche o terminal ao terminar.',
    AgentProvider.chatgpt =>
      'Um terminal foi aberto com "codex login". Entre com sua conta '
          'ChatGPT e feche o terminal ao terminar.',
    AgentProvider.gemini =>
      'Foi aberto um terminal do Gemini CLI. Escolha “Sign in with Google” e depois volte ao Gestor UFU.',
    AgentProvider.copilot =>
      'Um terminal foi aberto com "copilot login". Autorize com sua conta '
          'GitHub (Copilot Pro) no navegador e feche o terminal ao terminar.',
  };

  String get apiKeyHint => switch (this) {
    AgentProvider.claude => 'Crie em console.anthropic.com',
    AgentProvider.chatgpt => 'Crie em platform.openai.com',
    AgentProvider.gemini => 'Crie em aistudio.google.com',
    AgentProvider.copilot => 'O Copilot usa só a assinatura (login GitHub).',
  };

  String get defaultApiModel => switch (this) {
    AgentProvider.claude => 'claude-opus-5-5',
    AgentProvider.chatgpt => 'gpt-5',
    AgentProvider.gemini => 'gemini-2.5-pro',
    AgentProvider.copilot => '',
  };

  /// Argumentos que apagam o login guardado pelo CLI (null = o CLI não tem
  /// comando de logout; ver [AgentAccount]).
  List<String>? get logoutArgs => switch (this) {
    AgentProvider.claude => const ['auth', 'logout'],
    AgentProvider.chatgpt => const ['logout'],
    AgentProvider.gemini => null,
    AgentProvider.copilot => null,
  };
}

/// Conta de um agente. Cada provedor tem a conta padrão (id = nome do
/// provedor), que usa a configuração normal do CLI. O Claude Code e o Codex
/// aceitam também contas extras, cada uma com a sua pasta de configuração
/// (`CLAUDE_CONFIG_DIR` ou `CODEX_HOME`): assim várias contas ficam logadas
/// ao mesmo tempo e, quando os tokens de uma acabam, dá para usar outra. O
/// login é feito pelo próprio CLI; o Gestor não lê as credenciais.
class AgentAccount {
  const AgentAccount({
    required this.id,
    required this.provider,
    this.name = '',
  });

  factory AgentAccount.standard(AgentProvider provider) =>
      AgentAccount(id: provider.name, provider: provider);

  final String id;
  final AgentProvider provider;

  /// Nome dado pelo usuário às contas extras (ex.: "Trabalho").
  final String name;

  bool get isDefault => id == provider.name;

  /// Provedores cujo CLI aceita outra pasta de conta.
  static bool supportsExtra(AgentProvider provider) =>
      provider == AgentProvider.claude || provider == AgentProvider.chatgpt;

  /// Pasta das contas extras (só neste computador). Mantém o local dos
  /// antigos "perfis" do Orquestrador para não perder os logins feitos.
  static String directoryFor(String id) => paths.join(
    Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path,
    'GestorUFU',
    'orquestrador',
    'perfis',
    id,
  );

  String? get directory => isDefault ? null : directoryFor(id);

  /// Variáveis que fazem o CLI usar esta conta.
  Map<String, String> get environment {
    final dir = directory;
    if (dir == null) return const {};
    return switch (provider) {
      AgentProvider.claude => {'CLAUDE_CONFIG_DIR': dir},
      AgentProvider.chatgpt => {'CODEX_HOME': dir},
      _ => const {},
    };
  }

  /// Cria a pasta da conta extra; no Codex, guarda as credenciais em
  /// arquivo dentro dela (opção documentada), separadas das outras contas.
  Future<void> prepare() async {
    final dir = directory;
    if (dir == null) return;
    await Directory(dir).create(recursive: true);
    if (provider == AgentProvider.chatgpt) {
      final config = File(paths.join(dir, 'config.toml'));
      if (!await config.exists()) {
        await config.writeAsString('cli_auth_credentials_store = "file"\n');
      }
    }
  }

  /// Gera um id novo e único para uma conta extra chamada [name].
  static String newId(
    AgentProvider provider,
    String name,
    bool Function(String id) taken,
  ) {
    final base = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final stem = '${provider.name}-${base.isEmpty ? 'conta' : base}';
    var id = stem;
    var n = 2;
    while (taken(id) || id == provider.name) {
      id = '$stem-${n++}';
    }
    return id;
  }

  @override
  bool operator ==(Object other) => other is AgentAccount && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// Preferências do agente guardadas no cofre do Windows (Credential Manager),
/// fora do SharedPreferences: assim não vão para o banco compartilhado e as
/// chaves de API são lembradas entre aberturas do Gestor.
class AgentSettings {
  AgentSettings({
    this.provider = AgentProvider.claude,
    String? account,
    Map<String, String>? modes,
    Map<String, String>? models,
    Map<String, String>? cliPaths,
    Set<String>? signedOut,
    this.access = AgentAccess.manual,
    this.workDir = '',
    this.effort = '',
  }) : account = account ?? provider.name,
       modes = modes ?? {},
       models = models ?? {},
       cliPaths = cliPaths ?? {},
       signedOut = signedOut ?? {};

  /// Provedor da conta selecionada.
  AgentProvider provider;

  /// Conta selecionada na aba Agente ([AgentAccount.id]).
  String account;

  /// Conta selecionada (com as variáveis da pasta, se for conta extra).
  AgentAccount get selectedAccount =>
      AgentAccount(id: account, provider: provider);

  void select(AgentAccount value) {
    account = value.id;
    provider = value.provider;
  }

  /// Modo de autenticação escolhido para cada conta (a conta padrão de cada
  /// provedor usa o nome do provedor como chave).
  final Map<String, String> modes;
  final Map<String, String> models;
  final Map<String, String> cliPaths;

  /// Contas que o usuário desconectou manualmente: não reconectam sozinhas
  /// até um novo login.
  final Set<String> signedOut;

  AgentAccess access;

  /// Pasta de trabalho dos CLIs fora do modo "Só o Gestor" (vazio = padrão).
  String workDir;

  /// Nível de esforço/raciocínio ('' = padrão do modelo).
  String effort;

  static const efforts = ['low', 'medium', 'high', 'xhigh', 'max'];

  static String effortLabel(String value) => switch (value) {
    'low' => 'Baixo',
    'medium' => 'Médio',
    'high' => 'Alto',
    'xhigh' => 'Muito alto',
    'max' => 'Máximo',
    _ => 'Padrão',
  };

  /// Modo da conta [accountId].
  AgentAuthMode modeOf(String accountId) => AgentAuthMode.values.firstWhere(
    (m) => m.name == modes[accountId],
    orElse: () => AgentAuthMode.cli,
  );

  /// Modo da conta padrão de [p].
  AgentAuthMode modeFor(AgentProvider p) => modeOf(p.name);

  void setModeOf(String accountId, AgentAuthMode value) =>
      modes[accountId] = value.name;

  /// Modo da conta selecionada.
  AgentAuthMode get mode => modeOf(account);
  set mode(AgentAuthMode value) => setModeOf(account, value);

  /// Conecta sozinho ao abrir (como a extensão do VS Code), exceto se o
  /// usuário desconectou a conta selecionada.
  bool get autoConnect => autoConnectOf(account);
  set autoConnect(bool value) => setAutoConnect(account, value);

  bool autoConnectOf(String accountId) => !signedOut.contains(accountId);
  void setAutoConnect(String accountId, bool value) =>
      value ? signedOut.remove(accountId) : signedOut.add(accountId);

  /// Modelo da conta [accountId] (do provedor [p]). Contas extras sem
  /// modelo próprio usam o da conta padrão do provedor.
  String modelOf(String accountId, AgentProvider p, AgentAuthMode m) {
    final own = models['$accountId.${m.name}']?.trim() ?? '';
    if (own.isNotEmpty) return own;
    final shared = models['${p.name}.${m.name}']?.trim() ?? '';
    if (shared.isNotEmpty) return shared;
    return m == AgentAuthMode.apiKey ? p.defaultApiModel : '';
  }

  String modelFor(AgentProvider p, AgentAuthMode m) => modelOf(p.name, p, m);

  void setModelOf(String accountId, AgentAuthMode m, String value) =>
      models['$accountId.${m.name}'] = value.trim();

  void setModel(AgentProvider p, AgentAuthMode m, String value) =>
      setModelOf(p.name, m, value);

  String cliPathFor(AgentProvider p) => cliPaths[p.name]?.trim() ?? '';

  static const _storage = FlutterSecureStorage();
  static const _settingsKey = 'gestor_ufu_ai_agent_settings_v1';
  static String _apiKeyKey(String accountId) =>
      'gestor_ufu_ai_agent_api_key_$accountId';

  static Future<AgentSettings> load() async {
    try {
      final raw = await _storage.read(key: _settingsKey);
      if (raw == null) return AgentSettings();
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final provider = AgentProvider.values.firstWhere(
        (p) => p.name == json['provider'],
        orElse: () => AgentProvider.claude,
      );
      final account = '${json['account'] ?? ''}'.trim();
      return AgentSettings(
        provider: provider,
        account: account.isEmpty ? provider.name : account,
        modes: {
          ...Map<String, String>.from(json['modes'] as Map? ?? {}),
          // Versões anteriores guardavam um único modo para todos.
          if (json['modes'] == null && json['mode'] is String)
            json['provider'] as String? ?? 'claude': json['mode'] as String,
        },
        models: Map<String, String>.from(json['models'] as Map? ?? {}),
        cliPaths: Map<String, String>.from(json['cliPaths'] as Map? ?? {}),
        signedOut: {
          ...((json['signedOut'] as List?) ?? const []).map((e) => '$e'),
        },
        access: AgentAccess.values.firstWhere(
          (a) => a.name == json['access'],
          orElse: () => AgentAccess.manual,
        ),
        workDir: '${json['workDir'] ?? ''}',
        effort: '${json['effort'] ?? ''}',
      );
    } catch (_) {
      return AgentSettings();
    }
  }

  Future<void> save() => _storage.write(
    key: _settingsKey,
    value: jsonEncode({
      'provider': provider.name,
      'account': account,
      'modes': modes,
      'models': models,
      'cliPaths': cliPaths,
      'signedOut': signedOut.toList(),
      'access': access.name,
      'workDir': workDir,
      'effort': effort,
    }),
  );

  /// Chave de API da conta padrão de [p].
  static Future<String?> readApiKey(AgentProvider p) => readAccountApiKey(p.name);

  static Future<void> writeApiKey(AgentProvider p, String? value) =>
      writeAccountApiKey(p.name, value);

  /// Chave de API da conta [accountId] (cada conta tem a sua).
  static Future<String?> readAccountApiKey(String accountId) async {
    try {
      final value = await _storage.read(key: _apiKeyKey(accountId));
      return value == null || value.trim().isEmpty ? null : value.trim();
    } catch (_) {
      return null;
    }
  }

  static Future<void> writeAccountApiKey(
    String accountId,
    String? value,
  ) async {
    if (value == null || value.trim().isEmpty) {
      await _storage.delete(key: _apiKeyKey(accountId));
    } else {
      await _storage.write(key: _apiKeyKey(accountId), value: value.trim());
    }
  }
}
