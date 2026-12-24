# Gestor UFU v1.1.114

Corrige o caminho do duplo clique no Contas Pessoais Windows após retorno à
janela. A falha foi observada na instância aberta: o editor não abriu e uma
tentativa seguinte abriu a célula anteriormente selecionada.

O WebView encaminha botões usando uma posição de cursor armazenada; agora
ContasPointerBridge reconhece o duplo clique no Flutter e envia sua posição
real e o tamanho da área ao editor. O HTML resolve a célula nessa posição,
respeitando escala e limites, e conserva o tratamento de rascunhos. O evento
DOM de duplo clique não é usado em paralelo quando a ponte nativa está ativa,
evitando abrir duas vezes. No navegador comum permanece o caminho DOM.

Perder foco, ocultar a janela ou cancelar o ponteiro limpa o estado transitório
de arraste/clique sem apagar rascunhos, sessões ou dados financeiros. Entradas
fora da grade, sobre campos ou sobre o controle de expansão não abrem o editor.
Falha da chamada nativa em uma tela ainda montada exibe uma mensagem.

Validação: teste Flutter de clique simples, duplo com coordenadas exatas,
inatividade simulada de uma hora/retorno e arraste; teste Edge de ponte ativa,
seleção antiga, estado transitório, chamadas duplicadas e rascunhos; regressão
de transferência de linhas e rolagem. Teste de ponte incluído no CI Windows
e na release. Host manual atualizado para usar o mesmo widget de produção.
No teste Windows real após retorno à janela, a seleção antiga era E11 e o
duplo clique abriu H12, correspondente ao ponteiro, com uma única notificação
Flutter registrada e o caminho DOM desativado. Evidência local sintética em
build/contas-foco-native/native-validation.json. A hora de inatividade foi
simulada no teste Flutter; não representa um piloto de uma hora no Windows.

Windows/Android 1.1.114+115. Mudança no Windows; Android conserva funções e
assinatura de teste atuais. Nenhum lançamento ou anotação do usuário alterado.
