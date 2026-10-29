import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/auth/auth_session_lifecycle.dart';
import '../../../core/network/api_client.dart';
import 'notification_api.dart';
import 'notification_refresh_signal.dart';

class NotificationCenter extends ChangeNotifier
    implements AuthSessionLifecycle {
  NotificationCenter(this.apiClient, this.signal)
    : _api = NotificationApi(apiClient) {
    signal.addListener(_onSignal);
  }
  final NotificationApi _api;
  final ApiClient apiClient;
  final NotificationRefreshSignal signal;
  final RouteObserver<PageRoute<dynamic>> routeObserver =
      RouteObserver<PageRoute<dynamic>>();
  int unreadCount = 0;
  bool _authenticated = false;
  bool _disposed = false;
  int _generation = 0;
  Future<void>? _pending;
  bool _dirty = false;
  bool _loaded = false;

  void _onSignal() {
    unawaited(invalidate());
  }

  Future<void> invalidate() {
    _loaded = false;
    if (_pending != null) {
      _dirty = true;
      return _pending!;
    }
    return refresh();
  }

  Future<void> refresh() {
    if (!_authenticated || _disposed) return Future.value();
    if (_pending != null) return _pending!;
    if (_loaded) return Future.value();
    final generation = _generation;
    final future = _load(generation);
    _pending = future;
    return future;
  }

  Future<void> _load(int generation) async {
    try {
      do {
        _dirty = false;
        try {
          final result = await _api.getSummary();
          if (!_disposed && _authenticated && generation == _generation) {
            unreadCount = result.unreadCount;
            _loaded = true;
            notifyListeners();
          }
        } on Object {
          /* Preserve the last count on a network error. */
        }
      } while (_dirty &&
          !_disposed &&
          _authenticated &&
          generation == _generation);
    } finally {
      _pending = null;
      if (!_disposed && _authenticated && generation != _generation) {
        unawaited(refresh());
      }
    }
  }

  @override
  void onAuthenticated() {
    _authenticated = true;
    _generation++;
    unawaited(refresh());
  }

  @override
  void onSigningOut() => _clear();
  @override
  void onUnauthenticated() => _clear();
  void _clear() {
    _authenticated = false;
    _generation++;
    unreadCount = 0;
    _dirty = false;
    _loaded = false;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    signal.removeListener(_onSignal);
    super.dispose();
  }
}

class NotificationCenterScope extends InheritedNotifier<NotificationCenter> {
  const NotificationCenterScope({
    required NotificationCenter center,
    required super.child,
    super.key,
  }) : super(notifier: center);
  static NotificationCenter? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<NotificationCenterScope>()
      ?.notifier;
}
