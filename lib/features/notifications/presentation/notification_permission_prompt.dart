import 'package:flutter/material.dart';
import '../../../shared/widgets/orman_card.dart';
import '../../../shared/widgets/orman_buttons.dart';
import '../../../shared/widgets/orman_page_background.dart';
import '../data/notification_permission_controller.dart';

class NotificationPermissionScope
    extends InheritedNotifier<NotificationPermissionController> {
  const NotificationPermissionScope({
    required NotificationPermissionController controller,
    required super.child,
    super.key,
  }) : super(notifier: controller);
  static NotificationPermissionController? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<NotificationPermissionScope>()
      ?.notifier;
}

class NotificationPermissionGate extends StatelessWidget {
  const NotificationPermissionGate({
    required this.controller,
    required this.child,
    super.key,
  });
  final NotificationPermissionController controller;
  final Widget child;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) => NotificationPermissionScope(
      controller: controller,
      child: Stack(
        children: [
          Offstage(offstage: !controller.complete, child: child),
          if (!controller.complete)
            Positioned.fill(
              child: OrmanPageBackground(
                child: Scaffold(
                  backgroundColor: Colors.transparent,
                  body: SafeArea(
                    child: controller.checking
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const CircularProgressIndicator.adaptive(),
                                TextButton(
                                  onPressed: controller.continueToApp,
                                  child: const Text('Continuar'),
                                ),
                              ],
                            ),
                          )
                        : SingleChildScrollView(
                            padding: const EdgeInsets.all(24),
                            child: NotificationPermissionPanel(
                              controller: controller,
                              initial: true,
                            ),
                          ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class NotificationPermissionPanel extends StatelessWidget {
  const NotificationPermissionPanel({
    required this.controller,
    this.initial = false,
    super.key,
  });
  final NotificationPermissionController controller;
  final bool initial;
  @override
  Widget build(BuildContext context) {
    if (!initial && controller.state?.ready == true) {
      return const SizedBox.shrink();
    }
    final settingsAction =
        controller.requested ||
        (controller.state?.enabled == true &&
            controller.state?.channelEnabled == false);
    return OrmanCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Recibe avisos de tus pagos',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          const Text(
            'Activa las notificaciones para saber cuándo se confirma o rechaza un pago.',
          ),
          if (controller.state?.channelEnabled == false)
            const Text(
              'El canal de avisos de ORMAN está desactivado. Puedes activarlo desde los ajustes de notificaciones de ORMAN.',
            ),
          if (controller.error != null) Text(controller.error!),
          const SizedBox(height: 12),
          OrmanPrimaryButton(
            label: settingsAction ? 'Abrir ajustes' : 'Activar notificaciones',
            onPressed: controller.busy
                ? null
                : settingsAction
                ? controller.openSettings
                : controller.activate,
          ),
          if (controller.error != null)
            TextButton(
              onPressed: controller.busy ? null : controller.refresh,
              child: const Text('Reintentar comprobación'),
            ),
          if (initial)
            TextButton(
              onPressed: controller.continueToApp,
              child: const Text('Ahora no'),
            ),
          const Text(
            'La recepción de avisos también depende de la conexión y del servicio de notificaciones.',
          ),
        ],
      ),
    );
  }
}
