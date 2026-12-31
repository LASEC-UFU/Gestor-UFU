# Gestor UFU — ajuste local de webview_windows 0.4.0

Origem: pacote publicado webview_windows 0.4.0, Niklas Schulze.
Licença BSD-3-Clause mantida em LICENSE e nas fontes. A cópia inclui lib/,
windows/, pubspec.yaml e README upstream, com ajustes locais de ponteiro e roda.

Ajuste Dart: onPointerDown e onPointerUp de mouse enviam setCursorPos com a
posição do próprio evento antes de setPointerButtonState. Anteriormente o
clique dependia de um hover/move anterior para alimentar last_cursor_pos_ no
WebView nativo; retorno de foco ou ponteiro estacionário podia clicar no alvo
antigo. As chamadas seguem no mesmo MethodChannel e preservam sua ordem FIFO.

Teste de integração de widget do projeto verifica a ordem e a posição dos
eventos sem hover, usando os canais públicos do plugin com mocks.

Roda: o widget oferece `onPointerScroll`. Retornar `true` consome o evento para
um encaminhamento personalizado; retornar `false` mantém o comportamento nativo.
Contas usa esse ponto para enviar posição e modificadores atuais ao editor,
sem rolagem duplicada. Ctrl/Meta continuam no caminho nativo. A implementação
padrão envia a posição do próprio evento antes do delta, inclusive sem hover.
O caminho C++ usa `last_cursor_pos_` para atingir o controle sob o cursor.
O teste do plugin cobre consumo único e a ordem posição/delta no fallback.
