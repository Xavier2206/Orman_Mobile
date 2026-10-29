import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class NotificationPermissionState {
  const NotificationPermissionState({
    required this.enabled,
    required this.channelEnabled,
    required this.canRequest,
  });
  final bool enabled;
  final bool? channelEnabled;
  final bool canRequest;
  bool get ready => enabled && channelEnabled == true;
}

abstract interface class NotificationPermissionGateway {
  Future<NotificationPermissionState> inspect();
  Future<void> request();
  Future<bool> openSettings();
  Future<String> installationEpoch();
}

class NotificationPermissionController extends ChangeNotifier {
  NotificationPermissionController(this.gateway);
  final NotificationPermissionGateway gateway;
  NotificationPermissionState? state;
  bool checking = true, busy = false, invitation = false, complete = false;
  String? error;
  bool requested = false;
  bool _disposed = false;
  Future<void>? _initialization;
  Future<void> initialize() => _initialization ??= _initialize();
  Future<void> _initialize() async {
    try {
      await _inspect();
      if (_disposed || complete) return;
      if (state?.ready == true) {
        complete = true;
        return;
      }
      final epoch = await gateway.installationEpoch();
      final preferences = await SharedPreferences.getInstance();
      final key = 'orman-notification-invitation-$epoch';
      if (_disposed || complete) return;
      if (state?.ready == true || preferences.getBool(key) == true) {
        complete = true;
      } else {
        // Save before presenting, independently of login and of the response.
        if (!await preferences.setBool(key, true)) throw StateError('storage');
        invitation = true;
      }
    } on Object {
      error = 'No se pudo comprobar la autorización de notificaciones.';
      invitation = true;
    } finally {
      checking = false;
      _emit();
    }
  }

  Future<void> _inspect() async {
    try {
      state = await gateway.inspect();
      error = null;
    } on Object {
      state = null;
      error = 'No se pudo comprobar la autorización de notificaciones.';
    }
  }

  Future<void> refresh() async {
    if (checking || busy || _disposed) return;
    busy = true;
    _emit();
    await _inspect();
    busy = false;
    if (invitation && state?.ready == true) continueToApp();
    _emit();
  }

  Future<void> activate() async {
    if (busy || _disposed) return;
    busy = true;
    _emit();
    try {
      await _inspect();
      if (state?.ready != true) {
        if (!requested &&
            state?.enabled == false &&
            state?.canRequest == true) {
          requested = true;
          await gateway.request();
          await _inspect();
        } else {
          requested = true;
          if (!await gateway.openSettings()) {
            error = 'No se pudieron abrir los ajustes de notificaciones.';
          }
        }
      }
    } on Object {
      error =
          'No se pudo solicitar la autorización. Puedes continuar y usar la bandeja.';
    } finally {
      busy = false;
      if (invitation && state?.ready == true) continueToApp();
      _emit();
    }
  }

  Future<void> openSettings() async {
    if (busy || _disposed) return;
    busy = true;
    _emit();
    try {
      if (!await gateway.openSettings()) {
        error = 'No se pudieron abrir los ajustes de notificaciones.';
      }
    } on Object {
      error = 'No se pudieron abrir los ajustes de notificaciones.';
    } finally {
      busy = false;
      _emit();
    }
  }

  void continueToApp() {
    complete = true;
    invitation = false;
    _emit();
  }

  void _emit() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
