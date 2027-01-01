## Contas pessoais — barra única, opções da seção e referência automática

- Unificadas as linhas de célula/formatação e ações da seleção em uma barra compacta.
- Ações da seleção, desfazer/refazer, expandir/recolher todos e novo card usam ícones com dicas ao passar o mouse ou receber foco. Os nomes acessíveis e atalhos foram preservados.
- A seta do cabeçalho recolhe e expande a barra inteira, incluindo a formatação aberta, sem recriar os campos nem perder a seleção ou o rascunho.
- A barra usa rolagem horizontal quando a janela é estreita, mantendo uma única linha.
- Clicar no cabeçalho da seção abre as opções de Previsto/Realizado, um ou dois valores nos totais, o formato dos itens e o tipo Única/Previsto–Realizado. O menu mostra as opções atuais e preserva os totais e rascunhos.
- No mesmo menu, **Referência automática** copia uma fórmula para usar o total da seção em outra conta. O mês é o da célula selecionada; quando a seleção não é mensal, usa o mês atual. A fórmula identifica também a aba de origem.
- A referência automática usa **Previsto durante o mês**. Depois que o mês encerra, usa **Realizado quando for diferente de zero**; se estiver vazio ou zero, continua usando Previsto. A regra considera o ano da aba, inclusive a virada de dezembro para janeiro.
- As referências existentes **`.previsto` e `.realizado` continuam fixas**. A nova opção usa `.automatico`, por exemplo `='2027'!casa.janeiro.automatico`. Ela não altera os lançamentos originais e acompanha a virada do mês sem precisar editar a fórmula.

Validação: testes financeiros de referências fixas/automáticas, calendário, zero/vazio, dependências, referências entre anos e alterações de linhas; testes de interface para edição, formatação, clipboard, dicas, modos, largura reduzida, rolagem nativa e preservação de rascunhos. As correções de fluidez da v1.1.148 permanecem incluídas.

Release estável com MSI para atualização automática no Windows e APK Android.
