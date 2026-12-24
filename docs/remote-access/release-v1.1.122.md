# Gestor UFU v1.1.122

A prévia das anotações em Contas Pessoais mostra o valor calculado e a descrição
de cada item, em vez de exibir expressões extensas como SUMIF/ROWSET. A parcela
atual/total aparece somente em itens parcelados. O endereço da célula permanece
centralizado na primeira linha da caixa.

As fórmulas originais continuam armazenadas e atualizando os valores. A prévia
é calculada ao abrir e acompanha alterações nas células de origem, sem converter
fórmulas em valores fixos. Textos livres são preservados; falhas de cálculo são
indicadas como “Valor indisponível”. A correção não altera dados financeiros.

Testes unitários e de interface verificam resumo de quatro componentes, cálculo
no contexto da aba, atualização após editar a origem, preservação de notas,
tratamento de expressões inválidas e apresentação compacta.
