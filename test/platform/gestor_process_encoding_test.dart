import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestor_ufu/platform/services/gestor_process_environment.dart';

void main() {
  test(
    'ambiente do agente solicita UTF-8 para Python sem mudar o ambiente global',
    () {
      final env = GestorProcessEnvironment.variablesFor(
        Directory.systemTemp.path,
      );
      expect(env['PYTHONUTF8'], '1');
      expect(env['PYTHONIOENCODING'], 'utf-8');
      expect(env['GESTOR_UFU_WORKSPACE'], Directory.systemTemp.path);
    },
  );
  test(
    'Python e PowerShell preservam acentos na saída capturada em UTF-8',
    () async {
      final folder = await Directory.systemTemp.createTemp('gestor-encoding-');
      try {
        final file = File('${folder.path}${Platform.pathSeparator}texto.txt');
        await file.writeAsString('São Paulo: ação, células, fórmulas.');
        final script =
            '${GestorProcessEnvironment.powerShellUtf8Initialization}; '
            'python -c "print(\'c\\u00e9lulas, a\\u00e7\\u00e3o e f\\u00f3rmulas\')"; '
            'if (\$LASTEXITCODE -ne 0) { exit \$LASTEXITCODE }; '
            "Get-Content -LiteralPath '${file.path.replaceAll("'", "''")}'";
        final result = await Process.run(
          'powershell.exe',
          ['-NoProfile', '-Command', script],
          environment: GestorProcessEnvironment.variablesFor(folder.path),
          stdoutEncoding: utf8,
          stderrEncoding: utf8,
        );
        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(result.stdout, contains('células, ação e fórmulas'));
        expect(result.stdout, contains('São Paulo: ação, células, fórmulas.'));
        expect(result.stdout, isNot(contains('\uFFFD')));
      } finally {
        if (folder.parent.absolute.path != Directory.systemTemp.absolute.path) {
          throw StateError('Pasta temporária fora do diretório esperado.');
        }
        await folder.delete(recursive: true);
      }
    },
    skip: !Platform.isWindows,
  );
}
