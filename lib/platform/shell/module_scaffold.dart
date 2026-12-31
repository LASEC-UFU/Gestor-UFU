import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:gestor_ufu/core/theme/app_theme.dart';
import 'package:gestor_ufu/platform/module/module_registry.dart';
import 'package:gestor_ufu/platform/services/academic_term_service.dart';
import 'package:gestor_ufu/platform/ui/academic_term_selector.dart';
import 'package:gestor_ufu/presentation/widgets/common_widgets.dart';

/// Camada obrigatória de toda tela de módulo (docs/arquitetura/decisoes.md,
/// D3). A primeira linha é sempre:
///
/// Voltar · ícone + título do módulo · [actions] · Agente de IA + Tema
///
/// O título, o ícone e a cor vêm do registro do módulo ([moduleId]); um
/// módulo novo já nasce com os botões do Gestor. Para telas internas (editor,
/// prévia) use [title]/[icon] para sobrescrever e [onBack] para voltar a
/// outra rota.
class ModuleScaffold extends StatelessWidget {
  const ModuleScaffold({
    required this.moduleId,
    required this.body,
    this.title,
    this.subtitle,
    this.icon,
    this.titleIcon,
    this.actions = const [],
    this.actionsMaxWidthFactor = 0.5,
    this.showTerm = true,
    this.floatingActionButton,
    this.onBack,
    this.maxWidth = 1800,
    super.key,
  });

  final String moduleId;
  final Widget body;
  final String? title;
  final String? subtitle;
  final IconData? icon;
  final Widget? titleIcon;

  /// Botões do módulo na primeira linha (antes dos botões do Gestor).
  final List<Widget> actions;
  final double actionsMaxWidthFactor;
  final bool showTerm;
  final Widget? floatingActionButton;

  /// Padrão: volta ao painel.
  final VoidCallback? onBack;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final module = ModuleRegistry.instance.byId(moduleId);
    final accent = module?.accent ?? AppTheme.primary;
    return Scaffold(
      floatingActionButton: floatingActionButton,
      body: Container(
        decoration: BoxDecoration(gradient: AppTheme.bgGradient),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: Column(
                children: [
                  ModuleHeader(
                    title: title ?? module?.title ?? moduleId,
                    subtitle: subtitle,
                    icon: icon ?? module?.icon ?? Icons.extension_rounded,
                    titleIcon: titleIcon,
                    accent: accent,
                    actions: actions,
                    actionsMaxWidthFactor: actionsMaxWidthFactor,
                    showTerm: showTerm,
                    onBack: onBack ?? () => context.go('/'),
                  ),
                  Expanded(child: body),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Primeira linha padrão das telas de módulo (usada pelo [ModuleScaffold] e
/// por telas que montam o próprio Scaffold, como editores densos).
class ModuleHeader extends StatelessWidget {
  const ModuleHeader({
    required this.title,
    required this.icon,
    required this.accent,
    required this.onBack,
    this.subtitle,
    this.titleIcon,
    this.actions = const [],
    this.actionsMaxWidthFactor = 0.5,
    this.showTerm = true,
    this.onTermCreated,
    super.key,
  });

  final String title;
  final String? subtitle;
  final IconData icon;
  final Widget? titleIcon;
  final Color accent;

  /// Botões e indicadores do módulo, à direita, antes do período letivo.
  final List<Widget> actions;
  final double actionsMaxWidthFactor;
  final VoidCallback onBack;

  /// Mostra o seletor de período letivo (padrão em todos os módulos).
  final bool showTerm;

  /// Chamado quando um período novo é criado pelo seletor deste cabeçalho.
  final AcademicTermCreated? onTermCreated;

  @override
  Widget build(BuildContext context) {
    final terms = showTerm ? AcademicTermService.shared : null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
      child: LayoutBuilder(
        builder: (context, constraints) => Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            IconButton(
              tooltip: 'Voltar',
              onPressed: onBack,
              icon: const Icon(Icons.arrow_back_rounded),
              color: AppTheme.textSecondary,
            ),
            const SizedBox(width: 4),
            titleIcon ??
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: accent.withAlpha(40),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: accent, size: 24),
                ),
            const SizedBox(width: 12),
            // O título ocupa o espaço livre (reticências se faltar); tudo o
            // mais fica encostado à direita.
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
            if (actions.isNotEmpty) ...[
              const SizedBox(width: 16),
              // Em janelas estreitas as ações quebram linha (nunca estouram).
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth * actionsMaxWidthFactor,
                ),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: actions,
                ),
              ),
            ],
            if (terms != null) ...[
              const SizedBox(width: 8),
              AcademicTermSelector(service: terms, onCreated: onTermCreated),
            ],
            const SizedBox(width: 8),
            // Botões do Gestor: sempre no canto direito.
            const ThemeSelector(compact: true),
          ],
        ),
      ),
    );
  }
}
