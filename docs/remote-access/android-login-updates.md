# Acesso local, navegação e atualizações do APK

## Uso

Na primeira abertura desta versão, crie um nome ou e-mail local e uma senha
com pelo menos oito caracteres. Esse acesso pertence à instalação do celular;
não usa contas da UFU nem o servidor do projeto usado como referência visual.
Os computadores pareados continuam guardados separadamente.

Se houver biometria cadastrada no Android, marque **Usar impressão digital**.
A ativação exige uma confirmação do sistema. Depois é possível usar **Entrar
com impressão digital** ou a senha. Cancelar a biometria não abre o aplicativo.
O nome contempla também outras biometrias que o aparelho disponibilizar.

O aplicativo bloqueia ao ir para segundo plano. O bloqueio cobre todas as
rotas, não apenas a tela inicial, e mantém o módulo aberto para depois do
desbloqueio. Em **Segurança do aplicativo**, altere a senha e a preferência
de biometria. **Bloquear aplicativo** permite bloquear manualmente.

As funções antes colocadas na barra inferior ficam em **Abrir menu**, na
lateral. O menu reúne Início, Módulos, Tarefas, Agente e, na conexão anterior,
PowerShell. O computador ativo e o comando para trocá-lo também ficam ali.
Ao rolar um módulo para baixo, o cabeçalho recolhe; ao rolar para cima, volta.
O pequeno botão **Mostrar navegação** e o gesto da borda mantêm acesso ao menu.
Contas pessoais transmite somente a direção da rolagem da consulta local;
esse canal não recebe credenciais e não executa comandos.

## Atualização

O app verifica a release oficial ao abrir, ao retornar depois do intervalo de
checagem e por **Verificar atualização do app**. **Baixar e atualizar** baixa
para o cache privado, mostra progresso, confere tamanho e SHA-256 e abre a
confirmação de instalação do Android. O digest da API oficial ou o arquivo
`.apk.sha256` publicado na mesma release fornece a integridade esperada.

Se for necessário, o Android abre **Permitir desta fonte**. Ao conceder a
permissão e voltar, o app reaproveita o APK verificado e continua a instalação.
Não existe instalação silenciosa: a confirmação do Android permanece.
Falhas de download, pacote, versão e assinatura são apresentadas como erro;
abrir o instalador não é reportado como atualização concluída.

## Assinatura e publicação

A release v1.1.138 possui um aviso do próprio CI informando assinatura com
chave de teste. Uma chave diferente impede atualizar uma instalação existente.
O instalador Android continua impondo essa proteção; o app não tenta ignorá-la.
Uma chave privada não pode ser recuperada do APK. Sem a chave anterior, não se
deve prometer atualização sobre a instalação existente nem orientar apagar
dados ou desinstalar sem um pedido explícito do usuário.

Para publicar releases atualizáveis, configure no GitHub os Secrets:

- `ANDROID_RELEASE_KEYSTORE_BASE64`
- `ANDROID_RELEASE_STORE_PASSWORD`
- `ANDROID_RELEASE_KEY_ALIAS`
- `ANDROID_RELEASE_KEY_PASSWORD`

Use a chave compatível com a instalação a atualizar e mantenha a assinatura
estável nas próximas versões. Nunca coloque a chave, senhas ou conteúdo dos
Secrets em mensagens, commits, logs ou documentação. O CI agora interrompe
uma release sem assinatura configurada, em vez de publicar outro APK de teste.

O `versionCode` da release é derivado de `X.Y.Z` como
`X * 1000000 + Y * 1000 + Z`, com limites verificados. O nome da versão e o
pubspec móvel foram alinhados. Cada release publica também o checksum do APK.
O workflow de teste gera um piloto com identificador separado `.qrpilot`, para
não substituir a instalação principal nem apagar seus vínculos.

## Implementação e testes

O cofre `remote.appLock.v1` guarda o identificador e um verificador derivado
da senha com salt aleatório, usando PBKDF2-HMAC-SHA256 estabelecido. A senha
não é persistida em texto. O provedor nativo usa `SecretKeyFactory` em uma
fila de segundo plano; o provedor de compatibilidade roda em um isolate.
Não ler esse registro com ferramentas do agente.

Os testes usam exclusivamente cofre, dados e serviços sintéticos. Cobrem
cadastro, reabertura, senha inválida, biometria cancelada, pausa durante
autenticação, bloqueio de rotas, teclado, navegação lateral e cabeçalho,
download íntegro/incompleto, checksum, permissão e tentativa de instalação.

```text
cd mobile
flutter test --no-pub
flutter build apk --debug --no-pub
```

Os testes de plataforma simulam biometria e instalador. Uma confirmação com
impressão digital física e uma atualização entre APKs com a assinatura de
produção ainda precisam ser conferidas em um aparelho. Não declarar esses
ensaios realizados com base apenas nos testes automatizados.

Referências analisadas: `Marcelino-Morais/projfernanda` (formulário de login)
e `LASEC-UFU/LasecSlideFlow` (fluxo de atualização Android).
