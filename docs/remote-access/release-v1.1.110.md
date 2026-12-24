# Gestor UFU v1.1.110

Corrige a causa da rolagem ausente no WebView incorporado do Windows.
webview_windows 0.4.0 envia SendScroll para POINT{0,0}, fora da grade,
independentemente da posição real do ponteiro. O listener anterior na grade
não recebia esses eventos, embora funcionasse no navegador Edge comum.

O editor acompanha os eventos reais de ponteiro e recupera o destino dos
eventos de roda enviados à origem pelo plugin. Somente quando o ponteiro
está sobre a grade encaminha a rolagem para ela. Mantém roda vertical,
Alt/Shift + roda horizontal, proteção de diálogos e rascunhos. Não modifica
o plugin compartilhado nem os demais módulos com WebView.

Regressão automatizada inclui o evento originado em (0,0) e comprova que
rolar sobre o painel lateral não movimenta a grade. Falha reproduzida na
instância do Gestor do usuário, sem editar dados. A validação nativa usa
WebView2 e o mesmo plugin com pasta sintética, sem banco ou credenciais.
PASS com entrada da roda do Windows: vertical, Alt horizontal, sentidos
inversos e vertical após soltar Alt. Os eventos observados no componente
nativo tinham coordenadas (0,0) e destino formulaBar, confirmando a causa.
O último ponteiro é preservado durante a mudança de foco causada por Alt.

Host reproduzível sem banco do Gestor:
`flutter run -d windows -t test/manual/contas_scroll_webview_host.dart`.
Executar em debug permite coexistir com o Gestor aberto sem sua trava de
instância única. O host apresenta cem linhas sintéticas; verificar os dois
eixos com a roda real, sem confundir com o envio de eventos pelo Playwright.

Versões Windows/Android 1.1.110+111. Android mantém o comportamento atual
e a assinatura de teste existente no pipeline.
