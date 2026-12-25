# Cards únicos e Previsto/Realizado

Cabeçalhos B guardam cardModel {id UUID v4, type: dual, view: planned|actual,
preservePlanned/preserveActual: bool[12]}. Metadados rows[linha].cardAreas[id]
guardam a área (planned/actual). Na primeira conversão, contas com dados em
ambas as colunas recebem both. Contas de uma só coluna entram na área
correspondente, e contas novas vazias ficam no Previsto.
Cards sem modelo são únicos. Metadados acompanham shift, delete e transfer;
cópias de cards recebem IDs próprios e suas linhas são reassociadas.

Converter cria uma linha Realizado vazia e, sem dados realizados anteriores,
marca as linhas anteriores planned,
incluindo os cards aninhados. Ocultar uma área não remove seu conteúdo. Campos
das duas colunas mensais ficam livres para texto/valor/fórmula na área aberta.
Subtotais gerados somam ambos os campos de cada filho direto; linhas legadas
com área both mantêm o cálculo original por coluna para evitar dupla contagem.
Subtotais duplos somam filhos diretos por área, sem contar descendentes duas vezes.
Fórmulas personalizadas do Previsto são preservadas; a conversão confere seus
totais antes/depois e faz rollback em divergência. Converter para único reúne
linhas. O identificador anterior fica em singleCardAreaId para recuperar
as áreas ao converter de volta, inclusive após salvar e recarregar.

Tipo do card separa Organização das linhas, Totais da linha principal e
Colunas dos itens por mês. A linha principal pode ter uma coluna sem alterar
as mesclagens dos itens. A opção de acompanhar a área aberta exibe o subtotal
dessa área e oferece controles para alternar entre Previsto e Realizado.

O + e Expandir todos abrem diretamente no Previsto, inclusive depois de fechar
no Realizado. Sem dropdown ou diálogo de escolha. Uma área por card; azul
identifica Previsto e verde, Realizado. Nome e total ativo cinza no cabeçalho;
clicar no total oposto troca a área. Trocas resolvem rascunhos antes e conservam
o clipboard.

Uma solicitação pendingCardConversion {id, displayName, type} por aba permite
aplicar uma conversão explicitamente autorizada na primeira abertura pela nova
versão. Nome precisa identificar um único cabeçalho. Sucesso remove solicitação
e persiste; falha preserva os dados e mostra aviso. Não migrar outros anos.
Não incluir dados pessoais, backups ou snapshots nos commits/releases.

type: dual-planned-only na solicitação reserva as linhas antigas ao Previsto
mesmo quando têm fórmulas Realizado zeradas. Só permite iniciar Realizado vazio
se não existirem valores realizados não nulos, e preserva os campos antigos.
Versões anteriores que não reconhecem esse tipo recusam a solicitação sem migrar.

Testes: contas_dual_cards_test.cjs e contas_dual_cards_ui_check.py.
