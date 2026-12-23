# Cartões de comandos no Android

Correção de 23/12/2026 solicitada pelo operador: comandos não apareciam no chat.
O cliente ignorava `agent_tool`, não tratava `agent_tool_result`, e a projeção
do histórico remoto descartava entradas de ferramentas.

Agora o histórico transmite nome, entrada, resultado e erro das ferramentas.
Novas chamadas remotas são guardadas na mesma conversa e vinculadas pelo ID
da chamada. O Android mostra cartões expansíveis com IN e OUT/ERRO, paleta
do chat desktop, texto selecionável e saída com rolagem limitada. Abrir o
cartão não repete a ação nem substitui a aprovação exigida pela operação.
Saída ausente é identificada como não registrada, sem alegar sucesso.

PASS: 8 testes desktop de histórico/CAS/isolamento, incluindo ferramenta
salva, resultado e erro sem estado interno do provedor no payload remoto.
PASS: 10 testes mobile de cartões, eventos e regressão Markdown: tela320x480,
fonte1.6, temas claro/escuro, comandos recebidos ao vivo, resultado associado
por ID e eventos de outra conversa ignorados. A primeira execução identificou
Material ausente no cartão; corrigido e teste repetido com sucesso.

Validação de interface usa dados sintéticos. Nenhuma operação financeira,
alteração de grade ou chamada a provedor real foi feita para testar cartões.
Contas Pessoais continua em desenvolvimento separado; paridade geral dos
módulos não está concluída. Chamadas antigas que nunca foram registradas
pelo host anterior não podem ser reconstruídas.

Pacotes desta correção: Android1.1.102(103) e Windows no diretório
`build/android-command-cards/Release`. Instalação e hashes serão registrados
após a compilação.
