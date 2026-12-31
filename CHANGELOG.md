# Changelog

## 1.1.144 — 2026-12-31 — Salvamento leve de visualização e alinhamento

- Expandir/recolher e alternar áreas de cards enviam apenas o estado visual, sem serializar a pasta financeira inteira.
- Preferências de visualização ficam em um arquivo local pequeno com gravação assíncrona, evitando a regravação síncrona das preferências financeiras do Windows.
- Cabeçalhos alterados ou reordenados invalidam preferências antigas; valores, fórmulas, estilos e anotações não são alterados pela restauração visual.
- Botões de alinhamento esquerda/centro/direita acessíveis na barra de ações e no inspetor.
- Anotações e campos de anotações alinhados à esquerda, independentemente do alinhamento da célula.
- Versão e número de compilação visíveis no rodapé de Contas pessoais.
- Testes de ciclos repetidos incluindo salvamento, armazenamento separado, consulta e alinhamentos.

## 1.1.143 — 2026-12-31 — Expansão ágil de Contas pessoais

- Expansão e recolhimento reutilizam a tabela, os cabeçalhos e os índices das células e mesclagens.
- Linhas fora da tela são criadas sob demanda, reduzindo o custo da primeira abertura de seções grandes.
- Layout mensal e spans são reaproveitados, incluindo contas ainda não materializadas.
- Seleção, clipboard e formatação de intervalos grandes preservam o carregamento sob demanda.
- Navegação pelas setas e posicionamento das anotações usam os índices existentes.
- Medição de alturas atualiza somente as linhas necessárias, preservando rascunhos, congelamento e mesclagens.
- Novos testes de expansão e benchmark sintético reproduzível, com validação funcional incluída no CI.

## 1.1.142 — 2026-12-31 — Rolagem e seleção ágil em Contas pessoais

- Botão no cabeçalho para mostrar ou recolher a barra de ações sem reconstruir a tabela.
- Roda vertical sem Alt e horizontal com Alt pressionado, usando a posição e os modificadores atuais do Windows.
- Eventos de roda encaminhados uma única vez, preservando campos, menus, diálogos e rascunhos.
- Seleção atualizada uma vez por clique, sem remontar a janela de linhas ou forçar leituras de geometria.
- Mesclagens verticais organizadas em blocos para manter a virtualização ativa.
- Remoção de caminhos obsoletos, estado sem uso e trabalho duplicado no editor.
- Novos testes de rolagem nativa, seleção imediata, mesclagens e preservação dos dados.

## 1.1.141 — 2026-12-31 — Cabeçalho unificado de Contas pessoais

- Uma única faixa reúne carteira, título, subtítulo, modos, busca e ações no Windows.
- Visualização e Edição ficam sincronizadas entre o cabeçalho nativo e o editor.
- A faixa duplicada do editor integrado foi removida, preservando seleção e rascunhos.
- Layout validado sem quebra de linha em 1280 e 1916 px.
- Novos testes dos controles e do cabeçalho compartilhado na validação automática.

## 1.1.140 — 2026-12-31 — Interface de Contas pessoais

- Cards com cabeçalhos azuis, símbolos de categoria e contagem de itens.
- Cabeçalho financeiro integrado ao Gestor e identificação visual de cada mês.
- Modos Visualização e Edição separam os dados da organização estrutural.
- Menus de contexto com ícones, F2, acesso por teclado e alternativa para toque.
- Expansão reutiliza a tabela e as linhas, preservando rascunhos de edição.
- Desktop mantém os meses lado a lado; consulta Android mostra um mês por vez.
- Novos testes de interface, modos, cabeçalhos, clipboard e preservação da hierarquia.

## 1.1.139 — 2026-12-26 — Acesso e navegação no Android

- Login local por senha, com impressão digital opcional e bloqueio ao sair do app.
- Menu lateral substitui a navegação inferior; cabeçalho recolhe durante a rolagem.
- Download do APK com progresso, integridade e abertura do instalador do Android.
- Continuação após conceder permissão de instalação e mensagens para incompatibilidade de assinatura.
- Numeração móvel alinhada e assinatura estável obrigatória para novas releases oficiais.

## 1.1.138 — 2026-12-26 — Fluidez de Contas pessoais

- Rolagem com janela de linhas, preservando alturas, congelamentos, seleção e rascunhos.
- Editor acompanha a rolagem horizontal sem recalcular o layout na rolagem vertical.
- Seleção por endereço e formatadores monetários reutilizados reduzem trabalho repetido.
- Roda do Windows direcionada ao controle sob o cursor, com distância consistente.
- Consulta móvel evita atualizar o seletor de mês na rolagem vertical.
- Cópia completa conserva valores, fórmulas, notas e estilos após recarregar a tela.
- Testes de rolagem extensa, editor, clipboard e consulta móvel no fluxo de validação.

## 1.1.99 — 2026-12-23 — Recuperação de automações web

- Recuperação escalonada no executor existente, com alternativas e agente configurado.
- Skill de diagnóstico, formulário, navegação, sessão, retomada e aprendizado.
- Aprendizado persistente por processo e por contexto, com histórico e restauração.
- Pós-condições explícitas e marcador anterior ao envio para evitar duplicidades.
- Limites de tentativas, chamadas, tempo e tamanho de contexto; cancelamento do pedido de IA.
- Configurações e histórico na interface e comandos do agente.
- Proteção de capturas em formulários com credenciais, inclusive senhas em inputs text do SEI.
- Correção do fallback de links com fragmento e foco da aba ao iniciar um registro.
- Testes de recuperação, reutilização, interrupção, rollback e privacidade em navegador real.
- Pedidos de diagnóstico sem ferramentas nativas, com interrupção do transporte e teto de resposta.
- Verificação integrada no GitHub e documentação da arquitetura e dos 20 cenários de aceitação.
