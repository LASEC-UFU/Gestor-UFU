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
`build/android-command-cards/Release`.

PASS: builds Android e Windows concluídos. APK instalado via ADB com `Success`
e aberto no S23 Ultra; pacote conferido como1.1.102/code103. Dados preservados.
APK SHA256: `70A289F8A9DEA171900EB2CB7E50F5EA42C9DAD07F8794377FA7764CDAAFD80F`.
Windows app.so SHA256: `3D176E762DC459E1EA7DAE82D8AE21D42A056A39E64504E5E81CD9D926166D73`.
Kernel conferido: contém o source atual do serviço remoto; mudanças incompletas
de Contas Pessoais foram excluídas deste pacote e preservadas no repositório.

Código: `2e16c49`. O Windows em execução não foi encerrado, pois hospeda esta
conversa. Para ativar a correção do host, fechar voluntariamente todas as janelas
do Gestor e abrir `C:\Source Local\Gestor-UFU\build\android-command-cards\Release\GestorUFU.exe`.
Em seguida, reabrir a conversa no Android. Teste visual ponta a ponta dos cartões
reais ainda depende dessa troca de versão; não foi alegado como realizado.
