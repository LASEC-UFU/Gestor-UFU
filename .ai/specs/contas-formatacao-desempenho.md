# Formatação, dimensões e desempenho

Paleta HTML de 32 cores e #RRGGBB, independente do input color nativo (invisível
no WebView em composição). Botões do balde e fonte abrem painel junto à barra.
Cor aplicada imediatamente à seleção, fonte/preenchimento independentes.
Faixa cinza de área ativa não substitui a cor definida no cabeçalho.

Letras selecionam colunas, Shift/arraste cria intervalo e Ctrl permite colunas
não vizinhas. Formatação inclui todas as linhas físicas selecionadas, enquanto
estatísticas visuais consideram apenas linhas visíveis. Mesclagens são formatadas
inteiras. Valores/fórmulas/notas e identidades dos cards não mudam.

Arraste na borda do cabeçalho redimensiona: largura 20–2000px e altura 25–1000px.
Durante arraste há somente guia; o modelo é gravado uma vez ao soltar. Metadados
de rows/cols são mesclados, conservando cardAreas, hidden e outros campos.
Alturas continuam guardadas em pontos para compatibilidade com importação.

Book.structure mantém índice de cabeçalhos/limites por versão do modelo. Troca
de área não altera valores nem cria checkpoint de undo; preserva caches de cálculo
e estilos, reutiliza linhas DOM e coalesce apenas a persistência de navegação.
Edições financeiras continuam sendo salvas imediatamente. Renderização completa
invalida cache DOM, e formatação invalida/atualiza as linhas afetadas, inclusive
ocultas. Seleção/clipboard usam mapa de células, sem querySelector por célula.

formatRange altera estilos em lote, sem resetar o motor para cada célula. A
atualização visual é restrita às células alteradas. Regressões devem conferir
undo/redo, mudanças em fórmulas, linhas ocultas, colunas disjuntas e troca de aba.
