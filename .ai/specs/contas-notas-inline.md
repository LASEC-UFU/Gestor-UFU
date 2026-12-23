# Anotações por célula no Windows

Pedido: botão direito > Abrir anotações, linhas editáveis abaixo da célula e
caixa semelhante à nota do Excel ao passar o mouse sobre seu indicador.

As linhas são uma visão temporária da anotação da célula; não são inseridas
na pasta, não deslocam referências e não recebem dados de outras colunas.
As linhas reconhecidas pelo motor existente têm valor, descrição, parcela e
total. Textos livres permanecem editáveis e preservados. A interface não pede
data: datas/metadados antigos permanecem no formato de notas existente.

Salvar anotações preserva o valor e a fórmula. Salvar e somar nesta célula
é explícito, aplica-se apenas a células de valor sem fórmula e não projeta
outros meses. O comando já existente de recalcular anotação e parcelas segue
disponível; nenhuma regra financeira de projeção foi alterada neste incremento.

Rascunhos permanecem em memória até salvar. Mudar/fechar a anotação com edição
pendente pede descarte; alteração do workbook durante a edição impede salvar
uma cópia obsoleta. Textos são renderizados com textContent/input.value.
Tooltip mantém texto selecionável e rolagem, é limitado à janela e é ocultado
ao sair, rolar a grade ou redimensionar. O aviso amarelo permanente foi
substituído por uma descrição acessível e a caixa de hover.
