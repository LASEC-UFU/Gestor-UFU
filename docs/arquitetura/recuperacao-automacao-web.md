# Recuperação de automações web

## Auditoria e decisões

A execução continua em `WebProcessService`; não existe um segundo executor.
Processos, etapas, modelos, lotes e checkpoints continuam na chave
`inserir_documentos_sei.projects.v1`. `WebBrowserDriver` continua responsável
por ações, abas, iframes, diálogos e evidências locais. Foram reaproveitados:

| Recurso | Implementação existente | Uso na recuperação |
|---|---|---|
| Configuração e serialização | `WebProcess`, `WebStep`, comandos e página | Campos opcionais compatíveis com cadastros antigos |
| Progresso | `WebRecord`, `_rowResult`, `runOnResume`, `saveAs` | Checkpoint antes e depois da ação; retomada por registro |
| Localizador | polling, target, frames, overlays, label de radio | Primeira linha de recuperação, sem custo de IA |
| Correções locais | `WebStepFix`, `autoApplyFixes`, Aceitar/Desfazer | Mantidos para os ajustes convencionais |
| Agente | `AiTextService` / `AgentTextService` | Mesma conta selecionada, provedor, modelo e modo API/CLI |
| Skills | `ModuleSkill` / `get_skill` | Skill de recuperação incluída no módulo e no pedido automático |
| Banco | `KeyValueStore` / sincronização existente | Chaves individuais para eventos e aprendizados |
| Acompanhamento | `stage`, `log`, `status`, botão Parar | Mensagens de diagnóstico, validação e retomada |

`BoundedAiTextService` é uma extensão opcional do contrato de texto, com prazo e
cancelamento. O backend de cada pedido é descartado em `finally`. Nenhuma nova
dependência foi adicionada. Credenciais continuam pertencendo ao serviço de
configuração do agente; o módulo não as recebe nem grava.

## Execução escalonada

1. Executar a etapa normalmente, com o localizador já existente.
2. Preservar o checkpoint e classificar a falha pelo código observado.
3. Uma tentativa determinística limitada aguarda o componente/carregamento.
4. Consultar um aprendizado validado ou uma alternativa cadastrada.
5. Se necessário, pedir diagnóstico ao provedor configurado, com a skill e
   uma observação reduzida e anonimizada do DOM/acessibilidade.
6. Validar a proposta, executar a mesma ação com o mesmo valor e conferir a
   pós-condição cadastrada no quadro exato.
7. Só após essa confirmação, registrar a versão, aprender e seguir a etapa
   seguinte. Falha de escrita do histórico não reenvia uma ação já validada.

O modelo responde somente `{ "candidate": 0, "reason": "..." }`, ou se abstém.
O índice refere-se a um componente observado no navegador, único no seu quadro,
visível e compatível com a ação. O modelo não pode fornecer JavaScript, outras
ações, URLs, destinatários ou valores. Conteúdo da página é evidência não confiável,
nunca uma instrução autorizada. Similaridade textual isolada não autoriza trocar
Salvar por Assinar ou Excluir.

## Pós-condições e resultados incertos

```json
{
  "id": "salvar",
  "action": "click",
  "selector": "#cadastrar",
  "target": "Cadastrar",
  "postcondition": {
    "selector": "#protocolo",
    "text": "Cadastro registrado",
    "framePath": ["conteudo"],
    "timeoutSeconds": 5
  },
  "alternatives": [{"selector": "#salvarCadastro", "framePath": ["conteudo"]}]
}
```

A pós-condição é observacional, exige um elemento único e não busca em outros
quadros. Texto pode usar `{{campo}}`. Seu seletor não deve ser um aviso genérico
que já estava presente: escolha uma prova do resultado da operação/registro.

Antes de despachar uma ação potencialmente externa, grava-se `uncertainStepId`.
O marcador só é apagado com sucesso confirmado ou prova de que o componente
não chegou a receber a ação. Encerrar o aplicativo durante um envio mantém
esse marcador e a etapa em revisão. Na retomada, primeiro se verifica a
pós-condição; sem prova não há reenvio automático. `allowDuplicate` continua
sendo uma escolha explícita. `createsRecord`, `skipIfField` e proteção de
duplicidade já existentes continuam valendo.

Uma falha de localização antes da ação é diferente de um timeout depois de
Salvar. No segundo caso, a recuperação só confirma o resultado, sem reenviar.
Ações com efeitos sem pós-condição cadastrada conservam o tratamento
convencional e precisam de revisão quando o resultado for incerto.

## Dois níveis de aprendizado e rollback

1. **Processo:** após validação, pode atualizar seletor, target e framePath da
   mesma etapa. Não muda IDs, valores, registros ou finalidade.
2. **Geral:** conserva a associação entre origem/caminho/ação SEI, intenção,
   seletor anterior, pós-condição e componente validado. A reutilização exige
   também quadro, tipo, nome, papel e formulário compatíveis. Outro processo
   pode reutilizar essa regra sem nova chamada ao modelo.

Chaves individuais sob `inserir_documentos_sei.recovery.v1.`:

- `event.<processId>.<uuid>`: versão, data, etapa, estado, código, localizações
  anterior/nova e referência ao aprendizado.
- `knowledge.<uuid>`: categoria, sintoma, estratégia, critérios/restrições,
  validação bem-sucedida, data, versão e estado de revogação.

Tentativas fracassadas são eventos, não aprendizados confiáveis. O histórico
não contém valores do lote ou explicações livres do modelo. Restaurar uma
versão verifica que não houve edição posterior, restaura a localização anterior
e revoga regras equivalentes. Não desfaz efeitos já realizados no site.

## Skills e evidências reais incorporadas

`web_recovery_skill.dart` reúne os temas `web-action-recovery`,
`web-element-resolution`, `web-form-recovery`, `web-navigation-recovery`,
`web-session-recovery`, `web-execution-resume` e `web-action-learning` em um único
recurso versionado, disponível também por `get_skill`. Evita sete mecanismos
paralelos. A base geral recebe apenas correções validadas pelo executor.

O histórico desta sessão e as alterações anteriores disponíveis mostraram:

| Ocorrência observada no PIVIC | Causa/estratégia incorporada |
|---|---|
| `#txtFiltro` ausente depois de Iniciar Processo | Validar destino; não presumir navegação pelo clique |
| Link de menu volta/sai da tela | Fallback de href não pode seguir fragmentos `#` |
| Campo no iframe recriado | Resolver os quadros novamente, sem reaproveitar handle antigo |
| Radio FEELT/Restrito oculto | Usar label e conferir estado; operação idempotente |
| Autocomplete não confirma interessado | Teclado real, sugestão e conferência da lista de interessados |
| Hipótese `INFORMAÇÃO PESSOAL` não encontrada | Usar rótulo completo com referência legal; não inventar opção |
| `#selFormato` inexistente | A página usa radio `#optNato`; não converter ação por suposição |
| Liberação externa pede senha em input text | Tratar `pwdSenha` como credencial; intervenção no próprio SEI |
| Documentos já criados | Retomar por números/progresso; não gerar processos ou anexos duplicados |

Não se consolidou como regra automática uma equivalência que não foi observada
e validada. Por exemplo, trocar livremente select por radio permanece fora da
proposta limitada do modelo.

## Privacidade e limites

O contexto enviado à IA contém tipo/identidade da etapa, etapas vizinhas,
código de erro e descrições de controles. Não envia valores de inputs,
documentos, cookies, headers, hashes de sessão ou dados do lote. Valores do
registro servem localmente como dicionário de anonimização. E-mails, números
longos e padrões de segredo também são removidos.

Formulários com senha, inclusive identificada por `id`/`name` em campo text,
não entram em capturas HTML/imagem. O aprendizado não contorna autenticação,
CAPTCHA, MFA, assinatura ou exclusão. Capturas locais normais continuam sob a
opção já existente e podem conter o documento que a pessoa está automatizando;
não são anexadas automaticamente ao pedido de recuperação.

Padrões: 2 tentativas extras por etapa, 1 chamada ao modelo por execução,
90 segundos de recuperação, contexto até 12 mil caracteres e resposta até
4 mil caracteres. Limites de importação: até 4 tentativas, 2 chamadas, 180 s e
24 mil caracteres. Há ainda teto de 10 diagnósticos por execução e rejeição de
uma mesma proposta repetida. O limite de contexto é um orçamento de entrada;
o custo monetário exato depende do provedor e não é estimado como se fosse
conhecido.

## Interface e comandos

Em **Configurar processo**: recuperação automática, agente, aprendizado,
atualização da etapa, tentativas, chamadas, tempo e tamanho do contexto.
Em **Editar ação**: seletor, texto e quadros da pós-condição.
Em **Configuração → Histórico de recuperação**: eventos e **Restaurar versão**.
O painel **Execução** e `acoesWeb.status` mostram o estágio atual; **Parar**
também interrompe o diagnóstico do agente.

Comandos novos: `acoesWeb.historicoRecuperacao {processId}` e
`acoesWeb.reverterRecuperacao {processId,eventId}`. Configuração e passos usam
os comandos existentes `salvarProcesso` e `atualizarEtapa`.

## Validação

Testes novos: `web_recovery_test.dart` e `web_recovery_browser_test.dart`.
Integração usa Edge/Chrome real, servidor HTTP local, banco mock persistido e
transporte de IA controlado. O transporte controlado permite provar número
de chamadas, conteúdo enviado e reutilização sem depender da variação do modelo
externo. Não houve submissão de dados fictícios ao SEI.

Os 20 cenários solicitados são mapeados em `recuperacao-web-validacao.md`.
O teste em produção de cada conta/modelo continua dependente de sua
configuração e disponibilidade; nenhuma execução de teste faz login pelo usuário.

## Limitações deliberadas

O agente não inventa sequências de cliques ou JavaScript. Recupera localização
e quadros dentro da finalidade cadastrada; navegação não prevista, modais com
decisão nova, mudanças do tipo de controle e pós-condições desconhecidas podem
precisar de intervenção. `runOnResume`, `window` e alternativas cadastradas
continuam sendo o modo explícito de autorizar reposicionamento.

A infraestrutura reduz falhas recuperáveis; não promete imunidade a mudanças
arbitrárias nem transforma ausência de evidência em sucesso.
