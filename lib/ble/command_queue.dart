import 'dart:async';
import 'package:logger/logger.dart';
import '../main.dart';

typedef WriteCommand = Future<void> Function();

/// Fila serializada de comandos BLE com timeout e ACK opcional.
class CommandQueue {
  final String mac;
  final Duration timeout;
  final _queue = <_PendingCmd>[];
  bool _running = false;

  CommandQueue(this.mac, {this.timeout = const Duration(seconds: 5)});

  Future<bool> enqueue(WriteCommand cmd, {int notifyKey = -1}) {
    final c = _PendingCmd(cmd, notifyKey, timeout);
    _queue.add(c);
    _drain();
    return c.completer.future;
  }

  void ack(int key) {
    if (_queue.isNotEmpty && _queue.first.notifyKey == key) {
      _queue.first.completer.complete(true);
    }
  }

  void _drain() async {
    if (_running) return;
    _running = true;
    while (_queue.isNotEmpty) {
      final cmd = _queue.first;
      try {
        await cmd.run();
        if (cmd.notifyKey < 0) cmd.completer.complete(true);
        // se notifyKey >= 0 o completer é resolvido pelo ack()
        await cmd.completer.future.timeout(timeout, onTimeout: () {
          if (!cmd.completer.isCompleted) cmd.completer.complete(false);
          return false;
        });
      } catch (e) {
        if (!cmd.completer.isCompleted) cmd.completer.complete(false);
        log.w('[$mac] CommandQueue error: \$e');
      }
      if (_queue.isNotEmpty) _queue.removeAt(0);
    }
    _running = false;
  }
}

class _PendingCmd {
  final WriteCommand run;
  final int notifyKey;
  final Duration timeout;
  final completer = Completer<bool>();
  _PendingCmd(this.run, this.notifyKey, this.timeout);
}
