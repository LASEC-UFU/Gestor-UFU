# Gestor UFU v1.1.115

Contas Pessoais Windows: corrige o reconhecimento do duplo clique e estabiliza
o alvo quando o primeiro clique fecha um editor e desloca a tabela.

Diagnóstico medido na versão anterior: Windows configurado para500ms, mas
intervalo de350ms produziu dblclick no navegador sem gesto Flutter; com um
editor acima aberto, clicar na linha20 acabou abrindo25 após o deslocamento.

A ponte passa a usar eventos brutos e o tempo GetDoubleClickTime do Windows,
com tolerância de movimento e cancelamento de arrastes. O foco interno do
WebView não cancela o gesto enquanto o próprio processo continua em primeiro
plano; mudança real para outro aplicativo limpa o estado. O editor conserva
a célula do primeiro clique, inclusive com zoom e rolagem. Dois cliques fora
do intervalo configurado continuam sendo duas seleções simples.

webview_windows0.4.0 foi incluído em third_party com licença BSD-3-Clause
preservada: o Dart envia a posição do evento antes de cada botão down/up,
evitando depender de hover antigo. Nenhuma mudança no código nativo/ABI.
README.gestor.md descreve o ajuste; NOTICES mantém a licença upstream.

Testes automatizados cobrem intervalos de350/430ms e rejeição de600ms com
configuração500ms, foco interno e externo, clique sem hover e ordem das chamadas,
arraste, inatividade simulada, tabela deslocada, zoom, rascunhos e navegação.
Diagnóstico opcional do host de teste registra apenas coordenadas, horários e
foco, sem textos ou dados financeiros. Está desabilitado na aplicação normal.

Windows/Android1.1.115+116. O Android mantém funções e assinatura de teste
existentes. Nenhum lançamento, fórmula ou anotação pessoal alterado pelo ajuste.

Matriz Windows com cliques reais no host nativo:80/180/280/350/430ms abriram
a célula esperada;600ms não abriu, conforme limite500ms. No cenário que antes
abria25 ao clicar20, manteve20. Evidências sintéticas locais:
build/contas-clique-final-native/timing-corrected.json e layout-corrected.json.
Teste automatizado também cobre a troca de foco interna entre down/up; o foco
real para outro aplicativo invalida o gesto anterior. O projeto usa a mesma
ponte e o mesmo plugin do host de validação.
