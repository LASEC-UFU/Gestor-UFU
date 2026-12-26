import 'package:flutter/material.dart';
import 'package:gestor_remote_core/pairing.dart';
import '../../core/machines/machine_profile.dart';
import '../../core/session/machine_session_manager.dart';
import '../../remote_api.dart';
import 'scan_pairing_page.dart';
import '../security/local_lock_gate.dart';

final class MachineHub extends StatefulWidget {
  const MachineHub({super.key, required this.homeBuilder, this.onCheckUpdates});
  final VoidCallback? onCheckUpdates;
  final Widget Function(
    MachineProfile profile,
    RemoteApi? api,
    VoidCallback switchMachine,
  )
  homeBuilder;
  @override
  State<MachineHub> createState() => _MachineHubState();
}

final class _MachineHubState extends State<MachineHub> {
  final _directory = const LocalMachineDirectory();
  final _sessions = MachineSessionManager<RemoteApi>();
  List<MachineProfile> _machines = [];
  final _status = <String, String>{};
  MachineProfile? _selected;
  String? _error;
  bool _busy = true;
  bool _remember = true;
  bool _legacy = false;
  bool _catalogLoadFailed = false;
  bool _checking = false;
  final _probes = <RemoteApi>{};
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _machines = await _directory.load();
    } catch (_) {
      _catalogLoadFailed = true;
      _error =
          'Não foi possível abrir o catálogo protegido. Os registros não foram substituídos.';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _add() async {
    final text = await Navigator.of(
      context,
    ).push<String>(MaterialPageRoute(builder: (_) => const ScanPairingPage()));
    if (text == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final invite = PairingInvite.decode(text);
      for (final machine in _machines) {
        if (machine.machineId == invite.machineId &&
            machine.fingerprint != invite.fingerprint) {
          throw StateError(
            'O certificado mudou. Revogue e remova o vínculo anterior antes de confirmar uma nova identidade neste computador.',
          );
        }
      }
      final approved = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Vincular computador?'),
          content: Text(
            'Confirma o vínculo com “${invite.displayName}”? Leia o QR somente da tela do computador em que você ativou o acesso.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Vincular'),
            ),
          ],
        ),
      );
      if (approved != true) return;
      final profile = await RemoteApi.enroll(
        invite,
        await _directory.deviceId(),
        remember: _remember,
      );
      final next = [
        ..._machines.where((e) => e.machineId != profile.machineId),
        profile,
      ];
      await _directory.save(next);
      _machines = next;
      _status[profile.machineId] = 'Vinculado; disponibilidade não verificada';
    } catch (error) {
      _error = '$error';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _error = null;
    });
    final snapshot = _machines.toList();
    Future<void> probe(MachineProfile profile) async {
      if (!profile.credentialValid) {
        _status[profile.machineId] = 'Leia um novo QR para renovar o vínculo';
        return;
      }
      final api = RemoteApi.forMachine(profile);
      _probes.add(api);
      try {
        await api.check();
        _status[profile.machineId] = 'Disponível — verificado agora';
      } catch (_) {
        _status[profile.machineId] = 'Indisponível ou sessão inválida';
      } finally {
        await api.close();
        _probes.remove(api);
      }
      if (mounted) setState(() {});
    }

    for (var offset = 0; offset < snapshot.length && mounted; offset += 2) {
      await Future.wait(snapshot.skip(offset).take(2).map(probe));
    }
    if (mounted) setState(() => _checking = false);
  }

  Future<void> _connect(MachineProfile profile) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (!profile.credentialValid) {
        throw StateError(
          'Leia um novo QR no computador para renovar o vínculo.',
        );
      }
      await _sessions.select(
        MachineContext(
          ownerRef: profile.deviceId,
          machineId: profile.machineId,
        ),
        (_) async {
          final api = RemoteApi.forMachine(profile);
          try {
            await api.check();
            return api;
          } catch (_) {
            await api.close();
            rethrow;
          }
        },
      );
      if (mounted) setState(() => _selected = profile);
    } catch (error) {
      _error = '$error';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _switch() async {
    try {
      await _sessions.disconnect();
    } catch (_) {
      _error = 'Falha ao encerrar a conexão anterior. Tente novamente.';
    }
    if (mounted) {
      setState(() {
        _selected = null;
        _legacy = false;
      });
    }
  }

  Future<void> _remove(MachineProfile profile) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Desvincular computador?'),
        content: Text(
          'Revogar este celular em “${profile.displayName}” e remover o cadastro local? O computador precisa estar disponível.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Revogar e remover'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _busy = true);
    final api = RemoteApi.forMachine(profile);
    try {
      await api.revokeEnrollment();
      final next = _machines
          .where((e) => e.machineId != profile.machineId)
          .toList();
      await _directory.save(next);
      _machines = next;
    } catch (_) {
      _error =
          'Não foi possível confirmar a revogação. O cadastro foi mantido; tente com o computador ligado ou revogue na tela dele.';
    } finally {
      await api.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _sessions.disconnect();
    for (final api in _probes.toList()) {
      api.close();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final profile = _selected;
    final api = _sessions.active?.session;
    if (profile != null && api != null) {
      return widget.homeBuilder(profile, api, _switch);
    }
    if (_legacy) {
      return widget.homeBuilder(
        MachineProfile(
          machineId: 'legacy',
          displayName: 'Conexão anterior',
          host: '',
          port: 48761,
          fingerprint: '',
          deviceId: '',
          token: '',
          expiresAt: _legacyExpiry,
          transport: 'direct',
        ),
        null,
        _switch,
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Meus computadores'),
        actions: [
          const LocalSecurityButton(),
          if (widget.onCheckUpdates != null)
            IconButton(
              onPressed: widget.onCheckUpdates,
              tooltip: 'Verificar atualização do app',
              icon: const Icon(Icons.system_update),
            ),
          IconButton(
            onPressed: () => showLicensePage(context: context),
            tooltip: 'Licenças',
            icon: const Icon(Icons.info_outline),
          ),
          IconButton(
            onPressed: _busy || _checking ? null : _verify,
            tooltip: 'Atualizar disponibilidade',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (_busy) const LinearProgressIndicator(),
          const Text(
            'Leia uma vez o QR exibido pelo Gestor em cada computador. O catálogo fica somente neste celular.',
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          for (final machine in _machines)
            Card(
              child: ListTile(
                leading: const Icon(Icons.computer),
                title: Text(machine.displayName),
                subtitle: Text(
                  _status[machine.machineId] ?? 'Status desconhecido',
                ),
                onTap: _busy ? null : () => _connect(machine),
                trailing: IconButton(
                  onPressed: _busy ? null : () => _remove(machine),
                  tooltip: 'Desvincular computador',
                  icon: const Icon(Icons.link_off),
                ),
              ),
            ),
          CheckboxListTile(
            value: _remember,
            onChanged: _busy
                ? null
                : (value) => setState(() => _remember = value == true),
            title: const Text('Manter conectado'),
            subtitle: const Text(
              'Guardar a credencial no cofre do Android até a revogação ou a validade definida no computador.',
            ),
          ),
          FilledButton.icon(
            onPressed: _busy || _catalogLoadFailed ? null : _add,
            icon: const Icon(Icons.qr_code_scanner),
            label: const Text('Adicionar computador por QR Code'),
          ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: _busy ? null : () => setState(() => _legacy = true),
            child: const Text('Usar conexão anterior'),
          ),
        ],
      ),
    );
  }
}

// Const DateTime is not available; legacy placeholder is created at runtime.
final _legacyExpiry = DateTime.utc(2100);
