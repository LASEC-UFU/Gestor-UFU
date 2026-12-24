# Gestor UFU v1.1.117

Contas Pessoais permite criar e converter cards Únicos e Previsto/Realizado.
Botão direito no cabeçalho > Tipo do card… faz a conversão. No duplo, o + pede
qual área abrir, e o − recolhe. Abrir Previsto/Abrir Realizado no mesmo menu
troca a área diretamente. Expandir todos também oferece a escolha.

Previsto usa destaque azul; Realizado, verde. Nome da área aparece no cabeçalho.
As células da coluna oposta ficam hachuradas, sem conteúdo visível e bloqueadas
para edição. Somente uma área do card fica visível por vez. Trocas respeitam os
rascunhos e a escolha Salvar/Não salvar/Cancelar. Desfazer restaura conversões.

A conversão mantém linhas e valores existentes e cria uma linha Realizado vazia.
Quando já existem dados realizados, as contas anteriores participam de ambas as
visões exclusivas, com nomes compartilhados e valores independentes. Voltar a
Único reúne as linhas sem excluir dados. Subtotais comuns somam filhos diretos
por área; fórmulas personalizadas existentes são preservadas. Linhas e cards
copiados/movidos conservam suas áreas; cópias de cards ganham identidade própria.
Classificar na área Realizado usa sua coluna e não projeta parcelas futuras.

A conversão solicitada pelo operador para Despesas do Mês — 2027 é preparada por
metadado de migração na própria aba, a ser consumido uma única vez pela nova
versão. Preserva o Previsto e inicia o Realizado com uma linha vazia, sem mudar
2026. Backup do workbook é mantido fora do repositório. A versão antiga ignora
essa solicitação; é preciso abrir a compilação nova para aplicar e visualizar.

Validação: 43 testes Node e testes sintéticos de interface de cards, notas,
transferência, duplo clique, alinhamento/exclusão e interface geral. Conferência
em cópia privada preservou os totais e balanços dos 12 meses e a aba 2026.
Não foi feita nova validação Android físico nem ensaio de rede nesta entrega.
