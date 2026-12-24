# Gestor UFU v1.1.109

Contas Pessoais Windows trata explicitamente a roda do mouse na grade:
roda comum rola na vertical; Alt + roda rola na horizontal. Shift + roda
continua como alternativa horizontal. Deltas de trackpad nos dois eixos e
eventos em pixels, linhas ou páginas são respeitados. Alt é acompanhado
também pelo estado do teclado para eventos do WebView sem esse modificador;
perder o foco limpa esse estado. Ctrl/Command + roda conserva o comportamento
do navegador. Diálogos abertos preservam seu tratamento normal de rolagem.

Rolar sobre os campos do editor inline movimenta a planilha sem mudar seus
valores, nem salvar, fechar ou descartar o rascunho. O posicionamento do
editor continua acompanhando a área visível.

Teste automatizado contas_scroll_ui_check.py executado no Edge, com pasta
sintética: vertical/horizontal, reverso, liberar Alt, Shift, trackpad, unidades
de delta, foco perdido, campos e preservação integral dos dados/rascunhos.
Regressões do editor unificado e anotações também aprovadas. O teste manual
no WebView incorporado do computador do usuário permanece a confirmar.

Versões Windows e Android 1.1.109+110. Android mantém o comportamento atual
e a assinatura de teste existente do pipeline. Nenhum dado pessoal alterado.
