import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../contracts/models/tenant_installment.dart';
import '../../notifications/data/notification_refresh_signal.dart';

/// One GET at a time, shared by a quota route and its payment form.
class InstallmentRefreshController extends ChangeNotifier {
  InstallmentRefreshController(this.code, this.fetch);
  final int code;
  final Future<TenantInstallment> Function(int) fetch;
  TenantInstallment? data;
  Object? error;
  bool stale = true;
  bool loading = false;
  bool _dirty = true;
  bool _posting = false;
  bool _active = true;
  bool _disposed = false;
  int _revision = 0;
  Future<void>? _pending;
  NotificationRefreshSignal? _signal;
  final Set<Object> _visible = {};
  bool get verified => active && !stale && !loading && data != null;
  bool get active => _active && !_disposed;

  void bind(NotificationRefreshSignal? signal) {
    if (identical(signal, _signal)) return;
    _signal?.installmentChanges.removeListener(_onInvalidation);
    _signal = signal;
    signal?.installmentChanges.addListener(_onInvalidation);
    if (signal != null && !signal.isAuthenticated) _onInvalidation();
  }

  void _onInvalidation() {
    if (_signal?.isAuthenticated != true) {
      _active = false;
      _revision++;
      stale = true;
      loading = false;
      _emit();
      return;
    }
    final affected = _signal!.affectedInstallment;
    if (affected == null || affected == code) unawaited(refresh());
  }

  void setVisible(Object owner, bool visible) {
    if (visible) {
      _visible.add(owner);
      unawaited(_start());
    } else {
      _visible.remove(owner);
    }
  }

  void setPosting(bool value) {
    _posting = value;
    if (!value) unawaited(_start());
  }

  Future<void> refresh() {
    if (!_active || _disposed) return Future.value();
    _revision++;
    stale = true;
    _dirty = true;
    _emit();
    return _start();
  }

  Future<void> _start() {
    if (_pending != null) return _pending!;
    if (!_active || _disposed || _posting || _visible.isEmpty || !_dirty) {
      return Future.value();
    }
    final completer = Completer<void>();
    _pending = completer.future;
    unawaited(
      _load().whenComplete(() {
        _pending = null;
        completer.complete();
        if (_dirty) unawaited(_start());
      }),
    );
    return completer.future;
  }

  Future<void> _load() async {
    loading = true;
    error = null;
    _emit();
    try {
      do {
        _dirty = false;
        final revision = _revision;
        try {
          final result = await fetch(code);
          if (!_active || _disposed) return;
          if (revision == _revision) {
            data = result;
            error = null;
            stale = false;
          }
        } on Object catch (failure) {
          if (!_active || _disposed) return;
          if (revision == _revision) error = failure;
        }
      } while (_dirty &&
          !_posting &&
          _visible.isNotEmpty &&
          _active &&
          !_disposed);
    } finally {
      loading = false;
      _emit();
    }
  }

  void _emit() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _revision++;
    _signal?.installmentChanges.removeListener(_onInvalidation);
    super.dispose();
  }
}
