## Contas pessoais — foco, sincronização e WebView no Windows

- Corrigido o retorno de foco quando a pasta compartilhada não pode ser aberta: a falha não muda o serviço para o formato antigo de arquivo único, que relia e serializava o banco na interface.
- Mudanças de foco internas entre Flutter e WebView2 deixam de disparar sincronização. Voltar de outro aplicativo e a sincronização periódica permanecem ativos.
- Corrigida a atualização da textura quando chega um novo quadro do WebView2. A pintura é solicitada somente para a textura, sem reconstruir a página nem usar uma animação periódica.
- Corrigido o tamanho físico da captura ao redimensionar a janela ou mudar o DPI. O Flutter, a superfície nativa e o pool de captura passam a usar as mesmas dimensões.
- Pedidos repetidos de tamanho são agrupados. Trocar ou descartar o controlador encerra as assinaturas antigas.
- O processo de release compila explicitamente o aplicativo principal e confere a versão do executável e os assets de Contas antes de montar o instalador. O pacote inclui `release-build.json` com o commit e os hashes dos arquivos principais.

Validação local: cinco testes específicos da WebView e ensaio com 40 cliques nativos, todos com mudança de pixels confirmada, e oito redimensionamentos com a largura física esperada. No host isolado em Debug, a mediana entre clique e mudança observada foi 115,5 ms; esse ensaio não representa todos os serviços do aplicativo instalado.

O host Release compilado pelo próprio GitHub também foi medido na mesma máquina, com a planilha real copiada para a memória: 40/40 cliques tiveram apresentação confirmada, mediana de 120,9 ms e máximo de 201 ms. O pacote de produção foi baixado e conferido pelo manifesto. Esses primeiros controles não incluíam a configuração defeituosa de sincronização.

Um ensaio posterior iniciou os serviços reais em Release, com cópias temporárias das preferências em disco, da configuração da pasta e do armazenamento seguro. Ao alternar o foco Windows/WebView antes dos cliques, reproduziu primeiro clique rápido (30 ms), seguido de recolhimentos de 1,03–1,40 s. Com a correção da sincronização, mantendo a DLL antiga como controle, 12/12 cliques chegaram em até 42,5 ms e tiveram apresentação confirmada em até 177 ms. Esse ensaio identifica um mecanismo concreto para a lentidão; não garante a ausência de outros problemas em toda configuração.

O ensaio final usou o host completo compilado pelo GitHub, com os serviços reais e os binários novos: 60/60 alternâncias tiveram apresentação confirmada, mediana de 95 ms, percentil 95 de 113 ms e máximo de 189 ms. Não houve degradação ao longo da sequência nem intervalo Dart observado acima de 50 ms.

Esta release estável mantém o instalador MSI usado pela atualização automática. O rodapé de Contas pessoais identifica a versão como **v1.1.148**. O executável conserva a versão numérica compatível com os atualizadores anteriores; o número de compilação 149 fica no `FileVersion`, nos metadados numéricos e no manifesto do pacote.
