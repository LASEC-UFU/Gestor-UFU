# puppeteer 3.29.0 (cópia do Gestor UFU)

Código de https://github.com/xvrh/puppeteer-dart na versão 3.29.0 (licença
BSD-3, ver LICENSE), usado pelo Gestor via `dependency_overrides`.

Alterações (marcadas com "Gestor UFU" no código):

1. `lib/src/page/frame_manager.dart` — `_onExecutionContextDestroyed`
   procurava o contexto pelo `executionContextUniqueId`, mas o mapa é
   indexado pelo `id` numérico. O contexto destruído nunca era removido e,
   quando um quadro interno navegava sozinho (a visualização do processo no
   SEI, recarregada pela árvore), toda avaliação nele falhava com
   "Execution context was destroyed".
2. `lib/src/page/dom_world.dart` — um contexto novo substitui o anterior, e
   o aviso atrasado de destruição de um contexto antigo não apaga o atual.
3. `lib/src/page/frame_manager.dart` — o mundo utilitário (usado por
   `page.content`) só era registrado se a página ainda não tivesse um mundo
   com esse nome. Ao reconectar a um navegador já aberto (Gestor reiniciado,
   outra ferramenta), o mundo deixado pela conexão anterior impedia o
   registro e, depois da primeira navegação, `page.content` esperava para
   sempre. Agora a sessão registra o seu, e o contexto utilitário mais novo
   do quadro passa a valer (a página anterior guardada no cache de voltar
   não prende mais o mundo ao documento antigo).
4. `lib/src/browser.dart` e `lib/src/target_manager.dart` — eventos que
   chegam depois de `disconnect()` são ignorados (antes viravam o erro
   "Cannot add new events after calling close").
5. `pubspec.yaml` — aceita `archive` 3.6+ e `petitparser` 6+, exigidos pelo
   pacote `excel` 4.0.6 (o puppeteer só usa `ZipDecoder().decodeBytes` e o
   analisador de funções JavaScript, que compilam com essas versões).

Ao atualizar: trocar `lib/` pela versão nova e reaplicar as alterações se o
problema ainda existir na versão publicada.
