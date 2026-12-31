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

Superfície e captura: o widget envia o tamanho após o layout e agrupa pedidos
no mesmo quadro. Usa o DPI da própria View, acompanha mudanças de escala e
ignora tamanhos repetidos. A ponte nativa preserva as dimensões fracionárias
até arredondar para pixels físicos e usa essas mesmas dimensões na superfície,
nos limites do WebView2 e na recriação do pool de captura. O callback de tamanho
é registrado independentemente da assinatura do canal de eventos Dart.

Cada quadro capturado notifica o registrador de texturas e o widget Dart. O
widget invalida somente a pintura da RepaintBoundary da textura e solicita um
quadro ao Flutter, sem reconstruir a página nem usar um temporizador. Ao trocar
o controlador, cancela as assinaturas antigas e envia o tamanho para a nova
superfície. O descarte cancela as assinaturas e a ponte nativa interrompe a
captura antes de remover a textura.

Os testes de widget cobrem layout, DPI, dimensões fracionárias, supressão de
redimensionamentos repetidos, pintura sem reconstrução da página e troca e
descarte do controlador. O ensaio manual
`test/manual/contas_capture_native_profile.py` observa pixels da seção após
entrada nativa; `--resize-probe` verifica a largura física de uma barra CSS
durante oito mudanças de tamanho. Deve ser usado com o host isolado de teste.
