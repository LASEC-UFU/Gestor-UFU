# Changelog

## 1.1.150 — 2027-01-01 — Aplicar mudanças aos próximos meses

- Novo botão no editor de valor/anotações para aplicar mudanças aos meses restantes da mesma aba anual, mantendo a área Previsto ou Realizado.
- A prévia mostra valores antes/depois e anotações alteradas, inseridas ou removidas. Cancelar mantém o rascunho; Desfazer reverte a operação de uma vez.
- Anotações são localizadas pela descrição: só os campos alterados são atualizados, e a anotação é inserida quando não existe. As demais notas e os estilos dos destinos são preservados; descrições ambíguas interrompem a operação antes de gravar.
- Fórmulas e referências mensais por nome acompanham o mês de destino, incluindo a referência automática. Datas de novas anotações respeitam o calendário e parcelas não são criadas após seu término.
- O histórico da edição continua disponível após Salvar e reabrir a célula durante a sessão. A aplicação para em dezembro e não altera a aba do próximo ano.

## 1.1.149 — 2027-01-01 — Barra única, opções da seção e referência automática

- Fórmula, formatação e ações da seleção ficam na mesma linha, com botões de ícone e dicas de uso, incluindo os atalhos de teclado.
- A seta do cabeçalho recolhe e expande a barra inteira. Restaurar a barra preserva os campos, a seleção e o rascunho em andamento.
- Em janelas estreitas, a barra permite rolagem horizontal para manter os comandos acessíveis sem criar outra linha.
- Clicar no nome da seção abre um menu com a área Previsto/Realizado, um ou dois valores no cabeçalho, o formato dos itens e o tipo da seção. A opção atual fica marcada e mudanças de configuração podem ser desfeitas.
- A referência `.automatico` usa Previsto durante o mês e passa ao Realizado não zero após o encerramento do mês, considerando o ano da aba. Realizado zero ou vazio mantém Previsto; referências fixas `.previsto` e `.realizado` preservam seus resultados.
- O menu da seção permite copiar a referência automática do mês selecionado. A referência inclui a aba de origem e acompanha mudanças de posição das linhas; a virada do mês atualiza somente as dependências afetadas.

## 1.1.148 — 2027-01-01 — Foco, sincronização e apresentação da WebView de Contas

- Uma pasta compartilhada que falhou ao abrir preserva seu modo: retornar o foco não aciona o sincronizador antigo nem relê/serializa o banco inteiro.
- Transferências de foco entre Flutter e WebView2 dentro da mesma janela não disparam sincronização. Retornos de outros aplicativos e a verificação periódica continuam funcionando.
- Novos testes reproduzem a regressão de foco e preservam a sincronização ao voltar de outro aplicativo. O ensaio controlado em Release reproduziu primeiro clique rápido seguido de esperas de 1,03–1,40 s antes da correção; depois, os 12 cliques chegaram em até 42,5 ms.
- Novos quadros capturados invalidam somente a pintura da textura da WebView, sem reconstruir a página nem manter uma animação periódica.
- Redimensionamento e DPI usam o layout concluído e as mesmas dimensões físicas na superfície, no WebView2 e no pool de captura, evitando capturas no tamanho anterior.
- Pedidos de tamanho repetidos são agrupados; troca e descarte do controlador cancelam as assinaturas antigas e atualizam a nova superfície.
- O pacote Windows é compilado explicitamente com `lib/main.dart` e conferido antes de gerar o MSI: versão do executável, assets de Contas e manifesto com hashes dos binários e identificação do commit.
- `ProductVersion` mantém o formato numérico aceito pelo atualizador anterior; o número de compilação fica em `FileVersion`, nos campos numéricos e no manifesto.
- Testes verificam layout, DPI, pintura sem reconstrução, troca de controlador, descarte e entrada de ponteiro. O ensaio nativo com dados sintéticos confirmou 40 cliques e oito redimensionamentos.

## 1.1.147 — 2026-12-31 — Recolhimento com seleção grande e zoom nativo

- A soma de uma seleção grande deixa de percorrer e interpretar todas as mesclagens em cada mudança de seção. O índice mensal é reaproveitado e os agregados são invalidados por alterações de dados, seleção, área ou visibilidade.
- O destino da janela virtual é calculado antes de reconciliar as linhas ao recolher, evitando montar um destino com a posição de rolagem antiga e refazer o trabalho.
- Layouts de linhas ainda ocultas são invalidados quando muda a área de um card duplo.
- Ctrl com roda amplia/reduz a planilha; Ctrl com +/− e Ctrl+0 funcionam também quando o foco está na interface Flutter. Alt com roda continua horizontal, e roda sem modificadores continua vertical.
- Zoom grava apenas a preferência visual local, com eventos de roda agrupados por quadro; não regrava o banco financeiro a cada passo.
- Diagnóstico nativo ampliado para a página real, compilação release, seleção grande e seções fora do topo. Novo teste verifica 60 mudanças sem recalcular a seleção, invalidação após edição e preservação dos valores.

## 1.1.146 — 2026-12-31 — Menos trabalho nos ciclos de expansão

- Controles, ícones, contagens e espaçadores são reutilizados ao expandir/recolher, inclusive após atravessar o limite da janela virtual.
- Alturas já medidas são reaproveitadas; mudanças de texto, fonte, modo de edição e tamanho da janela invalidam somente as medidas necessárias.
- Cache limitado de visibilidade evita repetir varreduras de linhas em estados já visitados.
- Clicar na área que já está aberta não atualiza a grade nem agenda salvamento; a soma selecionada evita escritas idênticas no DOM.
- Expandir/recolher cancela a inércia de rolagem anterior, evitando continuar perseguindo posições do layout antigo.
- O caminho do arquivo de visualização é resolvido uma vez, evitando consultas nativas repetidas aos metadados do executável do Windows.
- Estados visuais idênticos não são gravados novamente, e eventos repetidos do mesmo cursor não reconstroem o widget WebView.
- Novo teste de 120 ciclos com zero recálculos, criações de elementos, leituras de geometria e recontagens após aquecimento; benchmark de sessão longa e diagnóstico nativo estendidos.

## 1.1.145 — 2026-12-31 — Reatividade por célula e sincronização sem bloquear a interface

- Estado reativo por célula, inspirado nos notificadores da tabela HART do `process_simul`, com dependências dinâmicas de fórmulas e formatação condicional.
- Edições comuns atualizam somente as células afetadas; cálculos dependentes são reutilizados quando o resultado intermediário não muda.
- Expandir/recolher altera a visibilidade das linhas e os controles da seção, sem reconstruir a grade nem recalcular os valores existentes.
- Linhas fora da tela são materializadas sob demanda; suas alterações de apresentação ficam pendentes até voltarem à área visível.
- Sincronização da pasta compartilhada reutiliza snapshots de grupos inalterados e executa a serialização e o checksum de grupos grandes em um isolate.
- Correção de bloqueios periódicos de aproximadamente um segundo na thread da interface, reproduzidos no diagnóstico nativo do Windows.
- Testes de reatividade, compatibilidade dos snapshots, sincronização entre computadores e medição nativa de cliques.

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
