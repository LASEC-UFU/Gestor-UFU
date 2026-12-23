# Gestor UFU v1.1.104

Windows e Android: acesso privado com Yggstack embarcado, pareamento por QR
sem catálogo na nuvem, identificação de computadores e sessões isoladas.
O agente Android lista conversas do computador, permite continuá-las e
renderiza Markdown com a identidade visual do desktop. Comandos têm cartões
de entrada/saída, rótulos e indicadores de atividade. A mesma conversa pode
ser acompanhada nos dois aparelhos sem apagar rascunhos locais ou permitir
dois turnos simultâneos.

Testes do incremento: 23 PASS (10 de histórico/store e13 de chat Android).
O pipeline executa esses testes antes de empacotar MSI e APK. Evidências
detalhadas: validacao-incremento-03.md,04.md e05.md nesta pasta.
O operador validou pareamento em dois computadores e acesso por rede móvel
no piloto anterior. A conferência visual final do espelhamento bidirecional
na versão instalada permanece pendente; não há declaração de paridade de
todos os módulos nem de validação institucional ou piloto de72h.

Contas Pessoais para Android continua em desenvolvimento e não integra este
incremento. Acesso remoto mantém as políticas institucionais e as permissões
da ferramenta. O pipeline Android utiliza a configuração de assinatura de
teste já existente no repositório; a identidade de assinatura ainda não é
uma chave de produção gerenciada. O aplicativo piloto USB usa outro
applicationId e não é substituído pelo APK de distribuição.

Versão interna de ambos os projetos:1.1.104+105. A tag v1.1.104 inicia o
workflow release.yml, que publica GestorUFU-1.1.104-windows.msi e
GestorUFU-1.1.104-android.apk juntos na release do GitHub.
