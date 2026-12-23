import 'package:flutter/material.dart';
import 'agent_message.dart';

class AgentActivity extends StatelessWidget {
  const AgentActivity({
    super.key,
    required this.child,
    this.running = false,
    this.isError = false,
    this.success = false,
  });
  final Widget child;
  final bool running, isError, success;
  @override
  Widget build(BuildContext context) {
    final colors = AgentChatColors(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 20,
            child: Padding(
              padding: const EdgeInsets.only(top: 11),
              child: Center(
                child: running
                    ? SizedBox(
                        width: 9,
                        height: 9,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colors.muted,
                        ),
                      )
                    : Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isError
                              ? colors.error
                              : success
                              ? const Color(0xff4a9958)
                              : colors.muted,
                        ),
                      ),
              ),
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}

String agentActivityLabel(String name) {
  final short = name
      .replaceFirst('mcp__gestor_ufu__', '')
      .replaceFirst(RegExp(r'^mcp__'), '');
  return switch (short) {
    'run_command' => 'Comando',
    'get_app_context' => 'Contexto do Gestor',
    'list_modules' => 'Listar módulos',
    'get_skill' => 'Ler skill',
    'list_keys' => 'Listar chaves',
    'term_storage_key' => 'Chave do período',
    'read_key' => 'Ler dados',
    'patch_json' => 'Alterar dados',
    'write_key' => 'Gravar dados',
    'delete_key' => 'Apagar dados',
    'WebSearch' || 'google_web_search' => 'Pesquisa na web',
    'WebFetch' || 'web_fetch' => 'Abrir página',
    'Read' || 'read_file' => 'Ler arquivo',
    'Write' || 'write_file' => 'Criar arquivo',
    'Edit' || 'MultiEdit' || 'replace' => 'Editar arquivo',
    'Bash' || 'PowerShell' || 'run_shell_command' => 'Comando',
    'Glob' || 'glob' => 'Buscar arquivos',
    'Grep' || 'search_file_content' => 'Buscar texto',
    'TodoWrite' => 'Lista de tarefas',
    'Task' || 'Agent' => 'Subagente',
    'ExitPlanMode' => 'Plano pronto',
    'read_spreadsheet' => 'Ler planilha',
    'read_document' => 'Ler documento',
    'memory_search' => 'Pesquisar na memória compartilhada',
    'memory_read' => 'Ler da memória compartilhada',
    'memory_save' => 'Gravar na memória compartilhada',
    'computer_screenshot' => 'Ver a tela',
    'computer_windows' => 'Listar janelas',
    'computer_cursor' => 'Posição do mouse',
    'computer_focus_window' => 'Trocar de janela',
    'computer_click' => 'Clicar',
    'computer_move' => 'Mover o mouse',
    'computer_drag' => 'Arrastar',
    'computer_scroll' => 'Rolar',
    'computer_type' => 'Digitar',
    'computer_key' => 'Teclas',
    _ => short,
  };
}
