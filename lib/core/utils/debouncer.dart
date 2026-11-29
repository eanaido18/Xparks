import 'dart:async';

/// Debouncer with immediate flush support (for symbol switch, pause, and dispose).
class Debouncer {
  final Duration delay;
  Timer? _timer;
  void Function()? _pendingAction;

  Debouncer({required this.delay});

  bool get hasPending => _pendingAction != null;

  void run(void Function() action) {
    _pendingAction = action;
    _timer?.cancel();
    _timer = Timer(delay, () {
      final pending = _pendingAction;
      _pendingAction = null;
      _timer = null;
      pending?.call();
    });
  }

  /// Executes any pending debounced action immediately.
  void flush() {
    _timer?.cancel();
    _timer = null;
    final pending = _pendingAction;
    _pendingAction = null;
    pending?.call();
  }

  void cancel() {
    _timer?.cancel();
    _timer = null;
    _pendingAction = null;
  }

  void dispose() => cancel();
}
