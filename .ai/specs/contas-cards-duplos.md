# Cards únicos e Previsto/Realizado

Cabeçalhos B guardam cardModel {id UUID v4, type: dual, view: planned|actual,
preservePlanned/preserveActual: bool[12]}. Metadados rows[linha].cardAreas[id]
guardam a área (planned/actual). Quando já há dados realizados na conversão,
linhas anteriores recebem both, preservando os dados nas duas visões exclusivas;
nomes dessas contas permanecem compartilhados, com valores próprios por coluna.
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
linhas e remove a vinculação de área desse card, preservando cards aninhados.

Escolha ao expandir e Expandir todos mostram uma área por card. Azul identifica
Previsto; verde, Realizado. Nome da área aparece também no cabeçalho, e a coluna
ativa fica cinza no cabeçalho, e clicar no total oposto troca a área. O + oferece
um dropdown com duas opções; clique externo e Esc fecham. Trocas resolvem rascunhos
antes e conservam o clipboard. Não mostrar diálogo grande de escolha de área.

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
