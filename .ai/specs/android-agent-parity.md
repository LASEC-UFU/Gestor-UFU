# Revisão Android — primeiro incremento: agente e formulários comuns

Pedido de 23/12/2026: priorizar histórico e continuidade do agente; revisar
módulos e layouts sem sobrecarregar o celular.

## Decisões

- Usar o histórico real `AgentConversation` do Gestor, sem outro login e sem
  enviar o estado interno dos provedores ao Android.
- Listar títulos e abrir a conversa escolhida no computador ativo. Retomar a
  sessão compatível do provedor; quando ela não existe nesse host/modo/conta,
  usar o mecanismo de transcrição já adotado pelo desktop.
- Uma interface por turno da conversa, com comparação de revisão ao salvar.
  Antes de continuar no PC, recarregar a versão que foi atualizada no celular.
- A execução remota permanece no modo Só o Gestor, com ferramentas nativas de
  shell/arquivo/navegador desabilitadas. Confirmações dos comandos continuam
  obrigatórias. O acesso remoto não vira uma API de comandos livres.
- Catálogo/conexão/sessão por máquina permanecem como no incremento anterior.

## Interface

Agente → Conversas: busca, lista do computador ativo e Nova conversa. Mensagens
construídas sob demanda, abertura no fim do histórico, rascunho por conversa.
Menu compacto para opções secundárias; teclado recolhe navegação e cabeçalhos
secundários. Microfone inicializa apenas quando acionado. PowerShell não aparece
no perfil privado que não permite essa capacidade.

Formulários comuns preservam JSON e valores booleanos iniciais, permitem
seletores largos e usam contrato compartilhado explícito para entradas e
saídas de arquivo. Caminhos locais livres não são aceitos; saídas são geradas
por tarefa no diretório gerenciado do host.

## Aceitação e limites

Verificar lista real, abertura, continuação, atualização posterior no desktop,
interrupção e confirmações por máquina. Testar layout com 320 px, fonte 1.6 e
teclado. Nenhum teste sintético autoriza afirmar paridade de todos os módulos.
Anexos do chat, operações dependentes de automação desktop e validação de cada
comando continuam exigindo etapas próprias. O fallback por transcrição mantém
o limite de contexto de 30.000 caracteres já existente; a visualização do
histórico completo não é truncada por esse limite do prompt.
