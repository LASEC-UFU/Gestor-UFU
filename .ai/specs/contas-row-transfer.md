# Linhas e cards transferíveis

Book.rowBlock captura a assinatura da aba e o intervalo inteiro; cards devem
estar recolhidos. Book.transferRows aplica uma reorganização atômica com rollback,
tratando substituição e inserção e remapeando referências em células e fórmulas
nas notas. A mesma operação move regras, metadados, mesclagens e formatação
condicional. Copiar aplica deslocamento relativo após o mapeamento estrutural;
referências absolutas continuam ligadas à célula correspondente da origem.

panelParents vincula cabeçalhos ao pai e panelEnds delimita o fim exclusivo de
um card inserido dentro de outro, permitindo contas ordinárias depois do filho.
visibleRows respeita todos os ancestrais recolhidos. Movimentos atualizam os
limites. ensurePanelRows não reaplica migração em abas já normalizadas.

ROWSET preserva a ordem de referências que ficam descontínuas, inclusive pares
SUMIF. Não executa JavaScript e não altera o formato de exportação JSON/CSV.
Subtotais simples reconhecidos são reconstruídos por filhos diretos; o Balanço
do Mês com adição simples na mesma coluna remove um subtotal filho se seu pai
já aparece na expressão. Demais fórmulas não são reinterpretadas por heurística.

UI: números selecionam linha inteira com bordas, clipboard interno por aba e
revisão, menu e Ctrl+X/C/V. Colagem resolve rascunhos e exige escolha de modo.
Recortar é adiado até colar. Mudança de dados invalida o clipboard. Linhas 1–5
não são transferidas. Operações que cortam mesclagens/cards são bloqueadas.

Testes sintéticos em contas_row_transfer_test.cjs e contas_row_transfer_ui_check.py.
Dados reais preparados para conferência permanecem somente em build ignorado;
nunca incluir snapshots privados em commits, APK ou release. Alterar dados reais
somente na aba autorizada e após carregar uma versão que compreenda a hierarquia.
