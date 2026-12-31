## Contas pessoais — apresentação da WebView no Windows

- Corrigida a atualização da textura quando chega um novo quadro do WebView2. A pintura é solicitada somente para a textura, sem reconstruir a página nem usar uma animação periódica.
- Corrigido o tamanho físico da captura ao redimensionar a janela ou mudar o DPI. O Flutter, a superfície nativa e o pool de captura passam a usar as mesmas dimensões.
- Pedidos repetidos de tamanho são agrupados. Trocar ou descartar o controlador encerra as assinaturas antigas.
- O processo de release compila explicitamente o aplicativo principal e confere a versão do executável e os assets de Contas antes de montar o instalador. O pacote inclui `release-build.json` com o commit e os hashes dos arquivos principais.

Validação local: cinco testes específicos da WebView e ensaio com 40 cliques nativos, todos com mudança de pixels confirmada, e oito redimensionamentos com a largura física esperada. No host isolado em Debug, a mediana entre clique e mudança observada foi 115,5 ms; esse ensaio não representa todos os serviços do aplicativo instalado.

O host Release compilado pelo próprio GitHub também foi medido na mesma máquina, com a planilha real copiada para a memória: 40/40 cliques tiveram apresentação confirmada, mediana de 120,9 ms e máximo de 201 ms. O pacote de produção foi baixado e conferido pelo manifesto. A pausa longa relatada na instalação anterior não foi reproduzida nos controles; esses resultados não estabelecem uma causa única para ela.

Esta release estável mantém o instalador MSI usado pela atualização automática. O rodapé de Contas pessoais identifica a versão como **v1.1.148**. O executável conserva a versão numérica compatível com os atualizadores anteriores; o número de compilação 149 fica no `FileVersion`, nos metadados numéricos e no manifesto do pacote.
