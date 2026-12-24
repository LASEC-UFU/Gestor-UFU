# Gestor UFU — ajuste local de webview_windows 0.4.0

Origem: pacote publicado webview_windows 0.4.0, Niklas Schulze.
Licença BSD-3-Clause mantida em LICENSE e nas fontes. O código nativo não foi
alterado. A cópia inclui lib/, windows/, pubspec.yaml e README upstream.

Ajuste Dart: onPointerDown e onPointerUp de mouse enviam setCursorPos com a
posição do próprio evento antes de setPointerButtonState. Anteriormente o
clique dependia de um hover/move anterior para alimentar last_cursor_pos_ no
WebView nativo; retorno de foco ou ponteiro estacionário podia clicar no alvo
antigo. As chamadas seguem no mesmo MethodChannel e preservam sua ordem FIFO.

Teste de integração de widget do projeto verifica a ordem e a posição dos
eventos sem hover, usando os canais públicos do plugin com mocks.
