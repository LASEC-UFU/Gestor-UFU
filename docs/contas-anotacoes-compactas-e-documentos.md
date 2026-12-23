# Anotações compactas e preenchimento orientado por documentos

O endereço da célula fica centralizado na primeira linha da caixa de hover.
O painel de edição tem um único cabeçalho Valor/Descrição/Parcela/Total;
os campos conservam nomes acessíveis individuais para leitores de tela.

Com o editor aberto, clicar em outra célula acompanha sua anotação ou fecha
o painel se ela não tiver nota. Rascunho pendente oferece Salvar, Não salvar
ou Cancelar. Salvar inválido mantém a célula original; cancelar mantém seu
rascunho e seleção. O salvamento não recalcula valores automaticamente.
Abrir/recolher painéis continua funcionando depois da troca de seleção.

A skill real do módulo e o roteamento geral do agente agora orientam:

- Documentos de despesas em cartão de crédito: anotações do Realizado de
  Despesas Crédito, quando comprovado o meio de pagamento.
- Débito/PIX/boleto pagos como despesas: Realizado de Despesas Débito.
- Holerite: rubricas em Rendimentos UFU e Descontos UFU no Realizado.
- Localizar as contas na pasta e o ano/mês correto, sem linhas fixas.
- Não confundir entrada CREDIT do OFX com cartão; não duplicar compras com
  pagamento da fatura nem salário líquido com rubricas do holerite.
- Preservar fórmulas e notas existentes, deduplicar, revisar pendências,
  aproveitar autorizações já dadas e esclarecer ambiguidades reais.

Nenhum documento financeiro pessoal foi lido ou alterado neste trabalho.
Testes sintéticos: duas suítes Edge; registro dos módulos em Flutter (6 testes).
O teste de navegação detectou um clique suprimido após recolher painel; o
estado de supressão agora expira no mouseup, e a repetição passou.
Validados salvar/descartar/cancelar entre anotação e célula vazia, erro de
parcela sem navegação, cabeçalho único e título centralizado, além das
regressões anteriores de fórmulas, soma explícita, texto e rascunho.

Pacote Windows será preparado em build/contas-notas-compactas/Release.
As skills são compiladas no Dart: este incremento precisa de AOT atualizado,
além do HTML. A inspeção final confere os fontes atuais no kernel.
