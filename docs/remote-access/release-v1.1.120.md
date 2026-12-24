# Gestor UFU v1.1.120

O + dos cards agora expande diretamente no Previsto, sem menu de escolha.
Ao fechar no Realizado e reabrir, volta ao Previsto. Expandir todos faz o mesmo.
Para trocar, clique no total Previsto/Realizado no cabeçalho. A área ativa fica
cinza; valores copiados/recortados permanecem disponíveis após a troca.

A verificação de atualização agora também funciona quando o Gestor é executado
fora de Program Files, incluindo cópias nas pastas build. O programa consulta
na abertura, ao voltar ao foco (com intervalo mínimo de cinco minutos) e a cada
30 minutos. O mesmo aviso é mostrado uma vez por versão em cada execução.

Instalações padrão mantêm o fluxo de atualização e reabertura automática.
Cópias portáteis/de testes oferecem Baixar instalador, abrindo o MSI oficial;
ao concluir, use o Gestor instalado pelo Menu Iniciar. Falhas de rede não
interrompem a abertura e deixam diagnóstico. Só são oferecidas releases estáveis
mais recentes e com MSI disponível. A publicação só ocorre com MSI e APK prontos.

Esta versão inclui as melhorias anteriores de Contas Pessoais: soma da seleção,
Ctrl+C/X/V de células e intervalos, cópia entre áreas/abas, mesclar/desmesclar,
duas colunas livres, alinhamento, notas e fórmulas, além das correções de UTF-8.
Dados financeiros, pareamentos e preferências não são reinicializados.

Computadores com versões antigas precisam consultar o GitHub ao abrir/reabrir
o Gestor. Cópias antigas que ignoravam atualizações fora de Program Files
precisam receber o instalador uma vez; a release não modifica processos antigos
já abertos. O novo comportamento de consulta periódica vale a partir desta versão.
