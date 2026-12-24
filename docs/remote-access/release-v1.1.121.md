# Gestor UFU v1.1.121

Contas Pessoais recebe uma paleta de cores dentro da tela. Clique na seta junto
ao balde ou ao A para escolher preenchimento ou fonte, ou informar #RRGGBB.
O cabeçalho do card também aceita a cor escolhida; a área ativa é indicada por
uma faixa cinza, sem esconder a formatação.

Clique nas letras para selecionar colunas. Use Shift/arraste para um intervalo
ou Ctrl+clique para colunas separadas e aplique a cor a todas de uma vez.
Arraste a borda direita da letra para ajustar largura e a borda inferior do
número da linha para ajustar altura. Dimensões e cores permitem desfazer/refazer.

O chaveamento Previsto/Realizado reaproveita cálculos e linhas da interface.
Formatação em lote não recalcula a pasta a cada célula. Seleção/clipboard usam
índice de células e a navegação agrupa gravações repetidas. Alterações de valores
continuam salvas imediatamente. Fórmulas, anotações e áreas são preservadas.

Medição local em planilha sintética de 180 linhas, 12 meses e 4 regras de cor,
com Edge headless: média de 6 trocas de área caiu de 1891ms para cerca de 173ms;
formatação de 20 células caiu de 2215ms para cerca de 15ms. Os tempos dependem
do ambiente e não constituem garantia para toda pasta ou computador.

Testes de interface verificam paleta, cores do cabeçalho, seleção não contígua,
redimensionamento pelo mouse, desfazer/refazer, persistência e caches atualizados.
Esta versão inclui as correções anteriores de clipboard, mesclagem e atualizador.
