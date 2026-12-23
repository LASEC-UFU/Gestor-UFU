/// Identifiers supplied by authenticated account/enrollment services, never by
/// matching a display name or e-mail. This object does not grant authorization.
final class MachineContext {
  MachineContext({required this.ownerRef, required this.machineId}) {
    if (ownerRef.trim().isEmpty || machineId.trim().isEmpty) {
      throw ArgumentError('Conta e computador devem ter identificadores.');
    }
  }

  final String ownerRef;
  final String machineId;

  @override
  bool operator ==(Object other) =>
      other is MachineContext &&
      ownerRef == other.ownerRef &&
      machineId == other.machineId;

  @override
  int get hashCode => Object.hash(ownerRef, machineId);
}

/// close() must stop requests and subscriptions without cancelling jobs that
/// have already been accepted by the desktop. It must be idempotent and may be
/// retried after failure. Server authorization is separate.
abstract interface class MachineSession {
  MachineContext get context;
  Future<void> close();
}

final class StaleMachineSession implements Exception {
  const StaleMachineSession();

  @override
  String toString() => 'A sessão deste computador não está mais ativa.';
}

/// A caller captures a lease before displaying a form/starting an operation.
/// An old form must never silently submit to the newly selected computer.
final class MachineLease<S extends MachineSession> {
  MachineLease._(this.session);
  final S session;
  MachineContext get context => session.context;
}

/// Lifecycle primitive for the upcoming machine selector. No credentials are
/// persisted here. It intentionally does not retry or redirect operations.
final class MachineSessionManager<S extends MachineSession> {
  MachineLease<S>? _active;
  bool _switching = false;
  int _revision = 0;
  int _mutations = 0;
  final _retired = <S>{};

  MachineLease<S>? get active => _active;
  bool get switching => _switching;

  Future<void> _closeRetired() async {
    for (final session in _retired.toList()) {
      await session.close();
      _retired.remove(session);
    }
  }

  /// The connector must verify gateway identity and host-specific enrollment.
  /// A failed selection leaves no active destination. The previous host can be
  /// selected again explicitly. The overlay node is owned by the transport,
  /// not by this per-host session, and is reused across selections.
  Future<MachineLease<S>> select(
    MachineContext target,
    Future<S> Function(MachineContext target) connect,
  ) async {
    if (_switching) throw StateError('Troca de computador em andamento.');
    if (_mutations != 0) {
      throw StateError('Aguarde a confirmação da operação antes de trocar.');
    }
    final current = _active;
    if (current != null && current.context == target) return current;
    _switching = true;
    final revision = ++_revision;
    _active = null;
    if (current != null) _retired.add(current.session);
    try {
      await _closeRetired();
      if (revision != _revision) throw const StaleMachineSession();
      final session = await connect(target);
      if (revision != _revision || session.context != target) {
        _retired.add(session);
        await _closeRetired();
        throw const StaleMachineSession();
      }
      return _active = MachineLease<S>._(session);
    } finally {
      _switching = false;
    }
  }

  void _requireActive(MachineLease<S> lease) {
    if (_switching || !identical(_active, lease)) {
      throw const StaleMachineSession();
    }
  }

  /// Results carry their original context. Late results from an old host are
  /// rejected; a command already accepted by that host is never repeated.
  /// Host-side tasks must be tracked separately by (context, jobId).
  Future<R> run<R>(
    MachineLease<S> lease,
    Future<R> Function(S session) operation, {
    bool mutates = false,
  }) async {
    _requireActive(lease);
    if (mutates) _mutations++;
    try {
      final result = await operation(lease.session);
      _requireActive(lease);
      return result;
    } finally {
      if (mutates) _mutations--;
    }
  }

  /// Invalidates leases immediately, including an enrollment still in flight.
  /// Token deletion and server revocation remain the account service's job.
  Future<void> disconnect() async {
    ++_revision;
    final current = _active;
    _active = null;
    if (current != null) _retired.add(current.session);
    await _closeRetired();
  }
}
