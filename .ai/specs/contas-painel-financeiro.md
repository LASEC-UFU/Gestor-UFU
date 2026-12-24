# Contas Pessoais: painel financeiro

A interface usa o modelo existente da pasta; não migra ou reescreve valores,
fórmulas, anotações, áreas ou estilos ao carregar. A composição de 2027 foi usada
como referência: saldos, receitas, descontos, categorias aninhadas, cartões e
compromissos continuam sendo os mesmos registros.

O eixo horizontal apresenta os meses com Previsto/Realizado, e o vertical as
contas e categorias expansíveis. Letras, índices numéricos e separadores vazios
não aparecem no painel. Os endereços internos continuam iguais, preservando
fórmulas, clipboard e compatibilidade com comandos. Cabeçalhos e nomes ficam
fixos durante a rolagem conforme as opções de congelamento.

Não há uma barra lateral permanente. Ações frequentes ficam no topo; Mais opções
abre um menu agrupado. Editar e formatar mostra o editor de fórmulas e controles
avançados sob demanda. O menu de cada card permite criar itens, renomear, converter
Único/Previsto-Realizado e excluir com confirmação. A alça lateral seleciona linhas;
cabeçalhos de períodos selecionam colunas, inclusive com Shift/Ctrl.

`cells[B<cabeçalho>].presentationKind` é metadado visual opcional: balance, income,
expense, reserve ou neutral. Não determina lançamentos, sinais, totalizadores ou
regras financeiras. Sem ele, a apresentação usa o nome e a hierarquia para escolher
uma identidade suave. A organização continua em cardModel; a aparência é independente.
Importação/exportação JSON, cópias e undo/redo preservam o metadado do card.

O motor e os caches existentes são reutilizados. Trocas de área reaproveitam os
elementos visuais; a atualização da identidade dos cabeçalhos ocorre na reutilização.
Rolagem vertical, Alt/Shift horizontal, seleção, clipboard, mesclagens, notas inline,
rascunhos e atalhos continuam nos fluxos existentes. Os espaços visuais da pasta
2027 foram conferidos: não havia dados nas colunas omitidas da apresentação.

Validação: 67 linhas nomeadas de 2027 alcançáveis nas duas áreas, sem gravação;
fixtures sintéticas para layout e interações, sem dados pessoais no repositório;
testes financeiros e suítes focadas de interface. A entrada contas_ui_check.py
agora aponta ao fluxo geral do painel; suítes focadas continuam verificando notas,
clipboard, transferência, dimensões e integração de ponteiros nativos.
