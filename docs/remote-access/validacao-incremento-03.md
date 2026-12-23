# Revisao Android: agente e formularios comuns

Data: 23/12/2026. Primeiro incremento do pedido de revisao geral.

## Escopo entregue no codigo

- Historico real por computador: listar, buscar, abrir e continuar conversas.
- Revisao ao salvar e turno exclusivo entre desktop e Android; restauracao de contexto nativo ou transcricao.
- Chat virtualizado, composer compacto, barra superior reduzida, rascunhos por conversa e microfone inicializado sob demanda.
- Formularios preservam JSON e booleanos; seletores usam largura disponivel.
- Contrato de arquivos compartilhado: uploads explicitamente permitidos e saidas por tarefa em pasta gerenciada. OFX permitido.

## Evidencias

| Verificacao | Resultado |
|---|---|
| Store/historico/contexto/conflitos desktop-mobile | PASS: 8 testes (inclui exportacao JSON real do modulo com dados sinteticos) |
| Mobile core + widgets, incluindo tela completa com teclado | PASS: 28 testes |
| Contrato compartilhado de arquivos | PASS: 3 testes |
| Android debug 1.1.100 (101) | PASS: compilado e instalado via ADB no S23 Ultra |
| Windows AOT + assets, mesmo engine e plugins do bundle release | PASS final: AOT/assets copiados para o bundle separado, sem reiniciar o app em uso |
| Provedor real: continuar conversa PC pelo Android | PENDENTE da nova instancia Windows |
| Operacoes de negocio de cada modulo | NOT_RUN nesta etapa |

Os 39 testes acima sao o conjunto executado neste incremento, incluindo regressao ja existente.
O teste integral encontrou area de historico de apenas 18 px com fonte1.6 em 320x480. Ajuste do composer elevou para106 px; mensagem selecionada e teclado passaram.
Um teste CAS inicial falhou porque comparava duas gravacoes identicas. Corrigido para duas mensagens divergentes, comprovando rejeicao da copia obsoleta.

## Inventario para as proximas validacoes por modulo

Os numeros abaixo sao do inventario de codigo de136 IDs, e nao indicam execucao funcional em Android.

| Modulo | Comandos inventariados | Validacao de negocio |
|---|---:|---|
| agenda-email | 8 | NOT_RUN |
| ajusta-horarios | 5 | NOT_RUN |
| audita-bancas | 9 | NOT_RUN |
| contas | 4 | NOT_RUN |
| diario | 7 | NOT_RUN |
| elabora-relato | 22 | NOT_RUN |
| equivalencia-alunos | 5 | NOT_RUN |
| inserir-documentos-sei | 30 | NOT_RUN |
| moodle | 13 | NOT_RUN |
| planos-ensino | 11 | NOT_RUN |
| planos-trabalho | 8 | NOT_RUN |
| progressao | 14 | NOT_RUN |

## Pacotes e proximo teste

Windows: `C:\Source Local\Gestor-UFU\build\android-review\Release\GestorUFU.exe`.
Android: `mobile/build/app/outputs/flutter-apk/app-debug.apk`, instalado como Gestor UFU Remoto - Teste QR.
APK SHA256: `880A69BC9DFB051ED9F73F950C955F5692A2DC1739A26384A4D0FE4B30DCCF8A`.

Fechar a instancia Windows anterior e abrir o bundle novo. No celular: conectar o computador, Agente, Conversas, selecionar uma conversa e enviar uma continuacao.
A instalacao preservou os vinculos. Nao foi enviado prompt de teste a um provedor real nem executada operacao de negocio em dados do usuario.

## Pendencias

- Confirmar historico real, resposta do provedor, streaming, interrupcao e aprovacao no S23 Ultra, e atualizacao posterior no desktop.
- Testar cada acao dos modulos com dados sinteticos, incluindo dependencias institucionais e arquivos.
- Anexos no chat, layouts especializados de todos os modulos, streaming de arquivo e funcionalidades restritas ainda nao representam paridade integral.
- O agente remoto fica em So o Gestor; ferramentas nativas e shell desabilitados. Automacao Web generica continua bloqueada.
- Historico visual completo e contexto do modelo sao distintos: na falta de sessao nativa, usa-se transcricao com limite existente de30000 caracteres.

Nao declarar a revisao geral concluida antes dos testes restantes.

Ordem definida pelo operador: terminar a validacao do agente e, em seguida,
priorizar Contas Pessoais com interface propria para celular, sem acrescentar
configuracoes tecnicas ao fluxo comum.

Codigo do incremento: commit `df0b952`. Referencia de rollback: `backup/pre-android-agent-20261223`.

O kernel do build final foi conferido para conter conta/provedor de origem, liberacao de turno antes da fila e exportacao contas.json.

## Ajuste visual do chat Android

O operador confirmou abertura da compilacao nova e apontou Markdown cru nas
respostas. Processo Windows confirmado em `android-review/Release`.
Android passa a usar `flutter_markdown_plus` 1.0.12, a mesma versao do desktop,
para respostas e texto em streaming. Paleta copiada de VsColors, com tamanho de
fonte adaptado ao toque, cartao de usuario e marcador das respostas como no PC.
Negrito, italico, titulos, listas e codigo sao renderizados; tabelas e blocos
largos rolam horizontalmente. Texto original e historico salvo nao sao alterados.
Texto digitado pelo usuario permanece literal, conforme o desktop.

Links HTTP/HTTPS podem ser abertos pelo gesto do usuario via navegador externo;
file/intent/javascript e URLs com credenciais sao recusados. Imagens externas
na mensagem nao iniciam acesso de rede automaticamente. Anexos protegidos
continuam pelos botoes autenticados existentes.

PASS: 10 testes focados (7 novos de Markdown/seguranca/temas e 3 de regressao
do chat completo e historico). APK 1.1.101(102) compilado nesta revisao;
instalado e aberto via ADB no S23 Ultra (Success, versionCode102). Confirmacao visual pelo operador ainda pendente.

APK do ajuste visual SHA256: `F32BAAFC729985C416A85B9FF8259FF81A4B8D2CC32B913551909068E100C7F5`. Links abrem por Intent HTTP/HTTPS do Android atraves de bridge interna; nenhuma biblioteca nativa adicional foi introduzida.
