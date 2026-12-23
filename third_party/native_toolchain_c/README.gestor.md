# Patch local do Gestor UFU

Base: native_toolchain_c 0.19.2 (pacote original do pub.dev, licença BSD mantida).

- Executáveis de compilador/linker são iniciados diretamente por Process.start,
  preservando espaços nos caminhos. Somente .bat/.cmd continuam usando shell.
- Logs registram os nomes das variáveis de ambiente, sem seus valores, para
  evitar copiar credenciais eventualmente presentes no ambiente de build.
- A declaração de workspace e dev_dependencies internos ao monorepo upstream
  foram retirados; fontes da biblioteca e dependências de runtime são mantidos.

Validação: testes Flutter focados do projeto e build Windows. Consultar o
relatório de validação para resultados; não pressupor sucesso por este arquivo.

Este patch não altera TLS, tokens, regras de negócio nem a versão do motor
Flutter usada na distribuição Windows. Remover o override quando uma versão
compatível upstream corrigir o problema e passar nos mesmos checks.
