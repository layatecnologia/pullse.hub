import 'dart:async';
import 'dart:collection';

import 'package:logger/logger.dart';

/// Uma entrada pendente na fila de comandos.
class _QueueEntry {
  final String id;
  final List<int> bytes;
  final Completer<void> completer;
  final int? expectedAckKey; // notifyKey que confirma execução (null = fire-and-forget)
  Timer? timeoutTimer;

  _QueueEntry({
    required this.id,
    required this.bytes,
    required this.completer,
    this.expectedAckKey,
  });
}

/// Fila serializada de comandos BLE para NUS.
///
/// Garantias:
/// - Um write por vez (aguarda ACK ou timeout antes do próximo)
/// - Timeout configurável por write (padrão 5 s)
/// - ACK confirmado por notifyKey recebido via [notifyAck]
/// - [cancel] descarta todos os pendentes emitindo erro
/// - [flush] aguarda a fila esvaziar
///
/// Uso típico:
/// ```dart
/// final queue = CommandQueue(
///   writeChar: nusWriteChar,
///   tag: mac,
///   onWrite: (bytes) async => await char.write(bytes, withoutResponse: true),
/// );
/// await queue.enqueue(NusCommands.startRealtimeHr(), expectedAckKey: kNusKeyHeartRate);
/// ```
class CommandQueue {
  final Future<void> Function(List<int> bytes) onWrite;
  final String tag;
  final Duration writeTimeout;

  final Logger _log;
  final _queue = Queue<_QueueEntry>();
  bool _busy = false;
  bool _disposed = false;
  _QueueEntry? _current;

  CommandQueue({
    required this.onWrite,
    required this.tag,
    this.writeTimeout = const Duration(seconds: 5),
    Logger? logger,
  }) : _log = logger ?? Logger();

  // ── Public API ─────────────────────────────────────────────────────────────

  /// Adiciona um comando à fila.
  ///
  /// [id] identifica o comando nos logs.
  /// [expectedAckKey] — se não-null, aguarda [notifyAck] com esse notifyKey
  ///   antes de liberar o próximo comando. Se null (fire-and-forget), avança
  ///   imediatamente após o write.
  ///
  /// Retorna um Future que completa quando o comando for confirmado (ou lançado
  /// em caso de timeout / cancelamento).
  Future<void> enqueue(
    List<int> bytes, {
    required String id,
    int? expectedAckKey,
  }) {
    if (_disposed) {
      return Future.error(StateError('[$tag] CommandQueue disposed'));
    }
    final entry = _QueueEntry(
      id: id,
      bytes: bytes,
      completer: Completer<void>(),
      expectedAckKey: expectedAckKey,
    );
    _queue.addLast(entry);
    _log.d('[$tag] enqueued cmd=$id (depth=${_queue.length})');
    _pump();
    return entry.completer.future;
  }

  /// Notifica que um notifyKey chegou — confirma o comando atual se bater.
  void notifyAck(int notifyKey) {
    final cur = _current;
    if (cur == null) return;
    if (cur.expectedAckKey == notifyKey) {
      _log.d('[$tag] ACK notifyKey=$notifyKey para cmd=${cur.id}');
      _complete(cur, null);
    }
  }

  /// Cancela todos os comandos pendentes com [reason].
  void cancel([String reason = 'cancelled']) {
    final err = StateError('[$tag] $reason');
    _current?.timeoutTimer?.cancel();
    _current?.completer.completeError(err);
    _current = null;
    while (_queue.isNotEmpty) {
      _queue.removeFirst().completer.completeError(err);
    }
    _busy = false;
    _log.w('[$tag] fila cancelada: $reason');
  }

  /// Aguarda a fila esvaziar (inclui o comando atual).
  Future<void> flush() async {
    if (_queue.isEmpty && !_busy) return;
    // Aguarda todos os futuros em voo
    final entries = [..._queue];
    if (_current != null) entries.add(_current!);
    await Future.wait(
      entries.map((e) => e.completer.future.catchError((_) {})),
    );
  }

  void dispose() {
    _disposed = true;
    cancel('disposed');
  }

  // ── Private ────────────────────────────────────────────────────────────────

  void _pump() {
    if (_busy || _queue.isEmpty || _disposed) return;
    _busy = true;
    _dequeue();
  }

  Future<void> _dequeue() async {
    if (_queue.isEmpty) {
      _busy = false;
      _current = null;
      return;
    }

    final entry = _queue.removeFirst();
    _current = entry;
    _log.d('[$tag] executing cmd=${entry.id}');

    // Timeout guard
    entry.timeoutTimer = Timer(writeTimeout, () {
      if (!entry.completer.isCompleted) {
        _log.w('[$tag] timeout cmd=${entry.id}');
        _complete(entry, TimeoutException('[$tag] cmd=${entry.id} timeout', writeTimeout));
      }
    });

    // Write
    try {
      await onWrite(entry.bytes);
      _log.d('[$tag] write ok cmd=${entry.id}');
    } catch (e) {
      _complete(entry, e);
      return;
    }

    // Fire-and-forget — avança imediatamente
    if (entry.expectedAckKey == null) {
      _complete(entry, null);
    }
    // Caso contrário aguarda notifyAck ou timeout (já agendado)
  }

  void _complete(_QueueEntry entry, Object? error) {
    if (entry.completer.isCompleted) return;
    entry.timeoutTimer?.cancel();

    if (error != null) {
      entry.completer.completeError(error);
    } else {
      entry.completer.complete();
    }

    if (_current == entry) {
      _current = null;
      _busy = false;
      _pump();
    }
  }
}
