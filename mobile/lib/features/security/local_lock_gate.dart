import 'dart:async';

import 'package:flutter/material.dart';
import '../../core/security/local_app_lock.dart';

class LocalLockScope extends InheritedNotifier<LocalAppLock> {
  const LocalLockScope({
    super.key,
    required LocalAppLock lock,
    required super.child,
  }) : super(notifier: lock);
  static LocalAppLock? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LocalLockScope>()?.notifier;
}

/// Covers the whole Navigator, including pushed routes and dialogs.
class LocalLockGate extends StatefulWidget {
  const LocalLockGate({super.key, required this.lock, required this.child});
  final LocalAppLock lock;
  final Widget child;
  @override
  State<LocalLockGate> createState() => _LocalLockGateState();
}

class _LocalLockGateState extends State<LocalLockGate>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!widget.lock.initialized) unawaited(widget.lock.initialize());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) widget.lock.setForeground(true);
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      widget.lock.setForeground(false);
    }
    if (state == AppLifecycleState.inactive && !widget.lock.busy) {
      widget.lock.lock();
    }
  }

  @override
  Widget build(BuildContext context) => LocalLockScope(
    lock: widget.lock,
    child: AnimatedBuilder(
      animation: widget.lock,
      child: widget.child,
      builder: (context, child) {
        final locked = !widget.lock.unlocked;
        return Stack(
          fit: StackFit.expand,
          children: [
            ExcludeFocus(
              excluding: locked,
              child: ExcludeSemantics(
                excluding: locked,
                child: Offstage(offstage: locked, child: child),
              ),
            ),
            if (locked)
              ScaffoldMessenger(
                child: HeroControllerScope.none(
                  child: Navigator(
                    onGenerateRoute: (_) => MaterialPageRoute<void>(
                      builder: (_) => ListenableBuilder(
                        listenable: widget.lock,
                        builder: (_, _) => LocalLoginPage(
                          key: ValueKey(widget.lock.configured),
                          lock: widget.lock,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}

class LocalLoginPage extends StatefulWidget {
  const LocalLoginPage({super.key, required this.lock});
  final LocalAppLock lock;
  @override
  State<LocalLoginPage> createState() => _LocalLoginPageState();
}

class _LocalLoginPageState extends State<LocalLoginPage> {
  late final _name = TextEditingController(text: widget.lock.username);
  final _password = TextEditingController(),
      _confirmation = TextEditingController();
  late bool _biometric = widget.lock.biometricEnabled;
  String? _validation;
  @override
  void dispose() {
    _name.dispose();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final lock = widget.lock;
    if (lock.busy) return;
    if (!lock.configured && _password.text != _confirmation.text) {
      setState(() => _validation = 'As senhas não coincidem.');
      return;
    }
    setState(() => _validation = null);
    final success = lock.configured
        ? await lock.unlock(
            _name.text,
            _password.text,
            biometric: lock.biometricAvailable ? _biometric : null,
          )
        : await lock.create(_name.text, _password.text, biometric: _biometric);
    if (success && mounted) {
      _password.clear();
      _confirmation.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final lock = widget.lock,
        theme = Theme.of(context),
        colors = theme.colorScheme;
    if (lock.loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!lock.initialized) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.lock_outline, size: 48),
                  const SizedBox(height: 16),
                  Text(
                    lock.error ?? 'Não foi possível abrir o acesso local.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: lock.initialize,
                    child: const Text('Tentar novamente'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    final configured = lock.configured, error = _validation ?? lock.error;
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(24, 40, 24, 28),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AutofillGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 68,
                        height: 68,
                        decoration: BoxDecoration(
                          color: colors.primaryContainer,
                          borderRadius: BorderRadius.circular(22),
                        ),
                        child: Icon(
                          Icons.school_outlined,
                          size: 34,
                          color: colors.onPrimaryContainer,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Gestor UFU',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      configured
                          ? 'Entre para continuar'
                          : 'Crie seu acesso neste aparelho',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 28),
                    TextField(
                      key: const Key('local-lock-name'),
                      controller: _name,
                      enabled: !lock.busy,
                      autocorrect: false,
                      textCapitalization: TextCapitalization.none,
                      autofillHints: const [AutofillHints.username],
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'Nome ou e-mail',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                    ),
                    const SizedBox(height: 16),
                    _PasswordField(
                      key: const Key('local-lock-password'),
                      controller: _password,
                      enabled: !lock.busy,
                      label: 'Senha',
                      onSubmitted: configured ? (_) => _submit() : null,
                    ),
                    if (!configured) ...[
                      const SizedBox(height: 16),
                      _PasswordField(
                        key: const Key('local-lock-confirm'),
                        controller: _confirmation,
                        enabled: !lock.busy,
                        label: 'Confirmar senha',
                        onSubmitted: (_) => _submit(),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Use pelo menos 8 caracteres.',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                    if (lock.biometricAvailable) ...[
                      const SizedBox(height: 12),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: _biometric,
                        onChanged: lock.busy
                            ? null
                            : (value) =>
                                  setState(() => _biometric = value == true),
                        title: const Text('Usar impressão digital'),
                        subtitle: const Text(
                          'Também aceita a biometria disponível no aparelho.',
                        ),
                      ),
                    ],
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          error,
                          style: TextStyle(color: colors.error),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: lock.busy ? null : _submit,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(50),
                      ),
                      child: lock.busy
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(configured ? 'Entrar' : 'Criar acesso'),
                    ),
                    if (configured &&
                        lock.biometricEnabled &&
                        lock.biometricAvailable) ...[
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: lock.busy ? null : lock.unlockBiometric,
                        icon: const Icon(Icons.fingerprint),
                        label: const Text('Entrar com impressão digital'),
                      ),
                    ],
                    const SizedBox(height: 20),
                    Text(
                      configured
                          ? 'A senha é deste aparelho. Não é a senha da UFU.'
                          : 'Seu acesso é local. Os computadores já pareados são mantidos.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PasswordField extends StatefulWidget {
  const _PasswordField({
    super.key,
    required this.controller,
    required this.label,
    this.enabled = true,
    this.onSubmitted,
  });
  final TextEditingController controller;
  final String label;
  final bool enabled;
  final ValueChanged<String>? onSubmitted;
  @override
  State<_PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<_PasswordField> {
  bool _hidden = true;
  @override
  Widget build(BuildContext context) => TextField(
    controller: widget.controller,
    enabled: widget.enabled,
    obscureText: _hidden,
    autocorrect: false,
    enableSuggestions: false,
    autofillHints: const [AutofillHints.password],
    onSubmitted: widget.onSubmitted,
    textInputAction: widget.onSubmitted == null
        ? TextInputAction.next
        : TextInputAction.done,
    decoration: InputDecoration(
      labelText: widget.label,
      prefixIcon: const Icon(Icons.lock_outline),
      suffixIcon: IconButton(
        tooltip: _hidden ? 'Mostrar senha' : 'Ocultar senha',
        onPressed: widget.enabled
            ? () => setState(() => _hidden = !_hidden)
            : null,
        icon: Icon(
          _hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined,
        ),
      ),
    ),
  );
}

class LocalSecurityPage extends StatefulWidget {
  const LocalSecurityPage({super.key, required this.lock});
  final LocalAppLock lock;
  @override
  State<LocalSecurityPage> createState() => _LocalSecurityPageState();
}

class LocalSecurityButton extends StatelessWidget {
  const LocalSecurityButton({super.key});
  @override
  Widget build(BuildContext context) {
    final lock = LocalLockScope.maybeOf(context);
    if (lock == null) return const SizedBox.shrink();
    return PopupMenuButton<String>(
      tooltip: 'Segurança do aplicativo',
      icon: const Icon(Icons.lock_outline),
      onSelected: (value) {
        if (value == 'lock') {
          lock.lock();
        } else {
          Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => LocalSecurityPage(lock: lock),
            ),
          );
        }
      },
      itemBuilder: (_) => const [
        PopupMenuItem(
          value: 'security',
          child: Text('Alterar senha e biometria'),
        ),
        PopupMenuItem(value: 'lock', child: Text('Bloquear aplicativo')),
      ],
    );
  }
}

class _LocalSecurityPageState extends State<LocalSecurityPage> {
  final _current = TextEditingController(),
      _next = TextEditingController(),
      _confirm = TextEditingController();
  late bool _biometric = widget.lock.biometricEnabled;
  String? _message;
  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_next.text != _confirm.text) {
      setState(() => _message = 'As senhas não coincidem.');
      return;
    }
    final pending = widget.lock.changePassword(
      _current.text,
      _next.text,
      biometric: _biometric,
    );
    setState(() => _message = null);
    final ok = await pending;
    if (!mounted) return;
    setState(() => _message = ok ? 'Senha atualizada.' : widget.lock.error);
    if (ok) {
      _current.clear();
      _next.clear();
      _confirm.clear();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.lock,
    builder: (context, _) => Scaffold(
      appBar: AppBar(title: const Text('Segurança do aplicativo')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(
            widget.lock.username,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 20),
          _PasswordField(
            controller: _current,
            label: 'Senha atual',
            enabled: !widget.lock.busy,
          ),
          const SizedBox(height: 16),
          _PasswordField(
            controller: _next,
            label: 'Nova senha',
            enabled: !widget.lock.busy,
          ),
          const SizedBox(height: 16),
          _PasswordField(
            controller: _confirm,
            label: 'Confirmar nova senha',
            enabled: !widget.lock.busy,
          ),
          if (widget.lock.biometricAvailable)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Usar impressão digital'),
              value: _biometric,
              onChanged: widget.lock.busy
                  ? null
                  : (value) => setState(() => _biometric = value),
            ),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(_message!),
            ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: widget.lock.busy ? null : _save,
            child: const Text('Salvar nova senha'),
          ),
        ],
      ),
    ),
  );
}
