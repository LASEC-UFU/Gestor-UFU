# Atividades e atualização da conversa nos dois sentidos

23/12/2026. Pedido: mostrar os indicadores e nomes de ferramentas como no
desktop e acompanhar mensagens enviadas no PC e Android na mesma conversa.

O Android usa os rótulos do desktop, incluindo Comando, Editar arquivo, Ler
dados e Pensou por Ns. Ferramentas e atividades têm marcadores de estado;
as informações de entrada/saída continuam expansíveis e selecionáveis.

Atualização de visualização por ID da conversa a cada2s com revisão. Respostas
sem mudança omitem as mensagens. O celular consulta apenas enquanto o app
está em primeiro plano, conectado e na aba Agente, sem envio próprio ativo.
Não escolhe outra conversa nem outro computador automaticamente.

O computador publica prévias temporárias durante seu turno, incluindo texto,
ferramentas e indicador de pensamento. O agente remoto também publica suas
prévias para a janela desktop. Estas cópias ficam em memória, separadas dos
salvamentos com revisão/CAS, e somem ao liberar o turno. Só seu proprietário
pode publicar. A janela desktop lê atualizações quando não é dona do turno;
antes do próximo envio, restaura o backend a partir do histórico durável,
evitando continuar com contexto antigo após mensagens recebidas do celular.

Sincronizam-se mensagens enviadas. Os rascunhos não enviados permanecem locais
e não são apagados ao receber atualização. A leitura por ID não muda a seleção
global do agente remoto. O nó de transporte e as sessões por máquina seguem
isolados; o controle de um turno por conversa continua valendo.

PASS: 10 testes desktop, incluindo dono das prévias, revisão durável inalterada,
descarte ao liberar, snapshot por ID sem mudar seleção, atividades e supressão
da retransmissão quando a revisão não muda. PASS: 13 testes mobile, incluindo
nomes de atividades, 320px/fonte1.6, Markdown, eventos e mensagem enviada no PC
aparecendo por atualização automática sem apagar rascunho ou duplicar mensagem.
Análise estática dos arquivos desktop alterados sem erros ou warnings;
informa apenas recomendações de estilo já existentes.

Testes usam dados sintéticos. Não foi enviada mensagem ao provedor real nem
lido histórico pessoal pelas ferramentas. A validação física bidirecional
depende de abrir o novo Windows e escolher a mesma conversa no Android.
Não foi declarada sincronização entre computadores desligados ou sem rota.

Dois testes adicionais validam o caminho da API sem query string, compatível
com a allowlist nativa Go já existente, e recusam traversal, troca de destino
e revisão livre. Nenhuma permissão da bridge foi ampliada. A leitura utiliza
`/api/v1/agent/conversation-view/<id>/<revisão-ou-initial>`.

Pacotes concluídos: Android1.1.103/code104 e Windows em
`build/android-chat-sync/Release`. Contas Pessoais continua separado deste pacote.

Android final compilado, instalado via ADB com Success e aberto no S23 Ultra,
sem limpar o armazenamento. APK SHA256:
`3659F86039E6847781A30C865B0482FEF09F166E774DB4D8D53BA5A985111170`.
Código dos ajustes: `0dea8d3` e `bd7360b`. Build Windows usa define de revisão
`GESTOR_BUILD_REV=bd7360b` para gerar um kernel independente do cache anterior;
conteúdo atual do serviço remoto e da rota do servidor conferido no kernel.
Respostas parciais são salvas também na interrupção/falha do backend, antes
de liberar a prévia, para que a atualização não reverta o texto já recebido.

PASS: pacote final Windows concluído e todos os seis fontes alterados do
serviço/store/IPC/janela conferidos no kernel utilizado. app.so SHA256:
`27190E913554348A038164141BD94993C31161B6CCC0CFE4299902E6ECFA7EC2`.
Executável: `C:\Source Local\Gestor-UFU\build\android-chat-sync\Release\GestorUFU.exe`.
O processo atual foi preservado porque hospeda esta conversa. Para ativar,
fechar voluntariamente o Gestor e abrir este executável, depois selecionar
a mesma conversa no mesmo computador pelo Android. Não precisa novo QR.
Teste visual real nos dois sentidos continua pendente dessa troca de versão.
