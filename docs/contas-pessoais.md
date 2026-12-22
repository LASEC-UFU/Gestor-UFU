# Contas pessoais

Abra **Contas pessoais** no painel do Gestor. Use **Importar Excel / JSON** para
ler sua pasta `.xlsm` ou `.xlsx`. O módulo não executa macros nem modifica o
arquivo original. Os dados financeiros não fazem parte dos assets do aplicativo.

Os comandos ficam em uma lateral recolhível, com ícones e o nome ao passar o
mouse. O botão no início da barra de fórmulas ou **Ctrl+F1** mostra/oculta essa
lateral; a preferência fica salva. Endereço, fórmula, cores e busca permanecem
disponíveis na linha superior, com controles compactos e dicas de identificação.

**Ctrl++** amplia e **Ctrl+-** reduz letras, linhas e colunas da planilha em
passos de 10%, entre 50% e 200%. **Ctrl+0** restaura 100%. Os controles também
ficam em Visualização na lateral, e o percentual aparece no rodapé. O zoom fica
salvo e não altera os dados nem a formatação original das células.

Cards fechados mostram **+**; cards abertos mostram **−**. Ao abrir um card,
suas linhas aparecem mesmo quando vieram ocultas da planilha Excel. A correção
do estado antigo é automática ao carregar o cadastro existente.

O cadastro fica em `contas.workbook.v1`, no banco do Gestor. **Salvar cópia JSON**
preserva todas as abas e o estado do módulo; **Exportar CSV da aba** salva os
valores calculados para uso em outros programas. O JSON pode ser reimportado.

Selecione uma célula mensal e use **Valor novo**, **Copiar mês anterior** ou
**Copiar e editar**. A cópia utiliza o valor calculado da mesma linha e do mesmo
tipo de coluna (previsto/realizado), sem vincular fórmulas ou copiar anotações.
O duplo clique também oferece esses modos. Em janeiro, a cópia utiliza dezembro
da aba do ano anterior. O balanço de janeiro soma automaticamente o balanço de
dezembro do ano anterior ao resultado de janeiro, com previsto e realizado separados.

Ao criar o próximo ano, escolha copiar todos os dados ou somente a estrutura e
as fórmulas. Para apagar vários campos de um painel, arraste sobre as células
ou use Shift + clique e pressione **Apagar valores e notas selecionados**.
Nomes, cores e totais dos painéis são preservados; Desfazer recupera a exclusão.

Uma carga privada preparada em `%LOCALAPPDATA%/GestorUFU/Contas/preenchimento-pendente.json`
é aplicada ao abrir o módulo e consumida uma única vez. O cadastro anterior é
copiado para a mesma pasta antes da substituição. As edições posteriores ficam
preservadas nas próximas aberturas; a planilha não é importada a cada início.

| Recurso da pasta original | No módulo |
| --- | --- |
| Abas financeiras e BDados | Somente anos nas abas; BDados migra para o banco, acessível por Configurações |
| Congelamento E4 / E76 | Quantidade original de linhas e colunas fixas; ajustável em Congelar painéis |
| Rolagem horizontal e vertical | Área de planilha com cabeçalhos e colunas fixos |
| Previsto / Realizado | Mesmas colunas mensais e fórmulas importadas |
| Somas, somas condicionais e saldos acumulados | Motor de fórmulas com referências relativas, absolutas e compartilhadas |
| Cores condicionais por tipo e valor negativo | Regras importadas e recalculadas após edição |
| Comentários | Indicador vermelho, leitura ao apontar e edição em Anotação |
| Botões VBA de inserir/calcular comentário | Inserir lançamento e Recalcular anotação e parcelas |
| Parcelamento | Projeção no previsto; virada de ano permanece pendente para escolher o ano seguinte |
| Importação de OFX | XML/SGML, classificação lembrada e deduplicação por banco/conta/FITID |
| Formulário de posicionar conta | Classificar pendentes com destino e memorização da descrição |
| + e − | Expansão e recolhimento por painel ou de todos os painéis |
| Inserção de grupos e escolha de cores | Novo painel, nomes de contas e cores de fundo/texto; totais incluídos nos balanços |
| Edição de células | Duplo clique, F2 ou barra de fórmulas; copiar/colar intervalos TSV |
| Organização por ano | Duplicar aba mantendo valores ou limpando entradas e notas |

O valor de um lançamento é **o valor de cada parcela**, com sinal negativo para
despesas. No realizado, não há projeção automática. O formato calculável das
anotações é `-12.99 - 10/01 - Compra - 01/03`, seguido opcionalmente de banco,
tipo e identificador. Texto livre é preservado; o recálculo avisa quando uma
linha não pode ser interpretada, em vez de apagá-la.

CSV bancário aceita cabeçalho `data;valor;descricao` e, opcionalmente,
`banco;tipo;id;parcela;total`. Datas: `dd/mm/aaaa` ou `aaaa-mm-dd`. Campos entre
aspas e valores com vírgula decimal são aceitos.

O motor implementa as funções utilizadas na pasta analisada (`SUM` e `SUMIF`),
aritmética e comparações, mais `ABS`, `ROUND`, `MIN` e `MAX`. Fórmulas não
suportadas ou circulares mostram erro explícito. As regras legadas inválidas
com `#REF!` são preservadas, sem produzir uma formatação inventada.

Os comandos `contas.listar`, `contas.importar` e `contas.exportar` ficam disponíveis
ao agente. A importação substitui o cadastro e exige confirmação pelo agente.
O editor usa WebView2 no Windows.

## Verificação

- `node --test test/modules/contas_engine_test.cjs`
- `dart --disable-dart-dev test/modules/contas_import_check.dart`
- `python test/modules/contas_ui_check.py` (Playwright e Microsoft Edge instalados)

Na pasta fornecida, as 1.487 fórmulas importadas foram comparadas aos valores
salvos pelo Excel: nenhuma divergência acima de um centavo. Os arquivos privados
e as extrações de teste ficam fora do versionamento.
