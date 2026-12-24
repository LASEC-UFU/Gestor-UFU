# Células, soma e mesclagem

Seleção por arraste/Shift+clique mantém Soma no canto direito do rodapé de abas.
selectionStats usa números/fórmulas de células visíveis; não inclui texto nem
áreas recolhidas. Erros ficam fora da soma e são informados no tooltip.

cellBlock captura uma matriz imutável com fórmulas/notas/estilos e mesclagens
completas. Ctrl+C/X/V na grade usam clipboard; em inputs continuam editando texto.
No Windows, a bridge Flutter usa Clipboard e serializa escrita/leitura. A leitura
só ocorre em pedido explícito de colagem, e a resposta tem ID e contexto de
destino/revisão; retorno atrasado em outro contexto é descartado. Não logar nem
persistir texto do clipboard. Trocar área não cancela a cópia/recorte.

Cópia desloca linhas/colunas relativas e preserva $. Recorte valida a origem,
move só depois de validar o destino e ajusta referências individuais e intervalos
completamente movidos; intervalos parcialmente recortados mantêm sua região.
Recorte entre abas qualifica referências que continuam na origem. Operação é
atômica, inclusive validação de fórmulas, e permite undo/redo. Não altera layout
de cards, e recorte de cabeçalhos/subtotais como células é recusado.

Clipboard de linhas/cards é separado, preservando seus atalhos. Uma nova captura
de um tipo cancela o outro; Esc cancela células pendentes. Paste aceita também TSV
de Excel com aspas e múltiplas linhas. Até 20.000 células por operação; proteções
de cabeçalho, separador e área oculta são verificadas. Mesclagens parciais falham.

Mesclar mantém só a primeira célula. Conteúdo/anotações adicionais exigem uma
confirmação concreta e com revisão protegida. Desmesclar remove o agrupamento;
Desfazer restaura também os conteúdos descartados.

Dentro da lista de uma área, ambas as colunas mensais são livres para texto,
valor/fórmula ou mesclagem. Subtotais comuns somam pares das linhas da área;
texto não entra na soma. Linhas legadas both mantêm cálculo por coluna.
Previsto projeta parcelas de qualquer das duas colunas; Realizado nunca projeta.
Cabeçalho expandido continua tendo total Previsto e Realizado, com a área ativa
cinza; clicar no outro total troca a lista, após resolver rascunhos.
O + e Expandir todos abrem diretamente no Previsto; o usuário troca pelo total
do cabeçalho quando necessário. Não oferecer escolha no ato de expandir.
