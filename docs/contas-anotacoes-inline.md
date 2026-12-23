# Anotações da célula: edição abaixo da grade e caixa ao passar o mouse

Em Contas Pessoais, clique com o botão direito na célula e escolha
**Abrir anotações**. O menu mantém as operações de linha do painel.
As anotações aparecem abaixo da linha, alinhadas à coluna selecionada.
Cada item reconhecido tem Valor, Descrição, Parcela e Total; notas livres
mantêm um campo de texto. Adicionar linha cria outro item e Texto livre
permite observações. O botão × remove uma linha do rascunho.

Tab muda o campo; Enter avança para o próximo item; Ctrl+Enter salva.
Salvar anotações mantém o valor e a fórmula. Para atualizar o valor pela
soma dos itens reconhecidos, use Salvar e somar nesta célula. Esse botão
não aparece em células com fórmula e não altera meses futuros.
Fechar e o item Fechar anotações recolhem a edição. Rascunhos não salvos
pedem confirmação antes de descarte. A caixa clara ao passar o mouse
mostra o conteúdo completo da nota com o indicador vermelho na célula.

Testes com dados sintéticos, sem acessar a pasta pessoal:

- PASS: contas_notes_ui_check.py, Edge headless: menu, hover limitado à tela,
  campos estruturados, nota livre, tecla Enter/Ctrl+Enter, isolamento por célula,
  fórmulas, soma explícita, desfazer/refazer, rascunho, validação de parcelas,
  bloqueio de sobrescrita após alteração e texto sem execução HTML.
- PASS: contas_ui_check.py: regressões de painéis, seleção, parcelas,
  congelamentos, zoom, restauração e anotações.
- PASS:16 testes do motor em contas_engine_test.cjs, sem alterar o motor.

Artefatos visuais sintéticos: build/notes-ui/anotacoes-inline.png e
build/notes-ui/caixa-anotacao.png. A primeira tentativa de regressão encontrou
a expectativa antiga de title nativo; o teste foi adaptado ao novo data-note
e à caixa própria. A versão nova do teste usa uma conta real da fixture,
sem depender de um número fixo de linha.

Pacote local: build/contas-notas-inline/Release/GestorUFU.exe.
Alteração restrita a HTML/JS de interface: o runtime Windows previamente
validado foi preservado e somente assets/contas/editor.html foi atualizado.
Não há diferenças Dart/Go entre a base do pacote e este incremento.
app.so SHA256:27190E913554348A038164141BD94993C31161B6CCC0CFE4299902E6ECFA7EC2.
HTML no código e no pacote SHA256:BD4C2BD85F5049A946CA9801212A0E74A2BBB2F542B177997CB3DAB431CF6F43.

O Gestor em execução não foi encerrado para não interromper o agente. É
necessário abrir o pacote acima para conferir a nova tela no aplicativo.
Esse ajuste novo de anotações é posterior à release v1.1.104 já publicada;
não está nos arquivos daquela release. O trabalho Android de Contas Pessoais
permanece separado e preservado.
