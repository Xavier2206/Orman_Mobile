import 'package:flutter/scheduler.dart';
import 'package:flutter/material.dart';
import '../../notifications/data/notification_center.dart';
import '../data/installment_refresh_controller.dart';

/// Uses the existing shared route observer, including covered routes.
mixin InstallmentRefreshBinding<T extends StatefulWidget> on State<T>
    implements RouteAware {
  InstallmentRefreshController get quotaController;
  RouteObserver<PageRoute<dynamic>>? _observer;
  PageRoute<dynamic>? _route;
  bool _rebuildQueued = false;

  // The shared controller can notify while the next route is being built.
  void rebuildQuota() {
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase !=
        SchedulerPhase.persistentCallbacks) {
      setState(() {});
      return;
    }
    if (_rebuildQueued) return;
    _rebuildQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _rebuildQueued = false;
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    bindQuotaRoute();
  }

  void bindQuotaRoute() {
    final center = NotificationCenterScope.maybeOf(context);
    quotaController.bind(center?.signal);
    final route = ModalRoute.of(context);
    if (_observer != center?.routeObserver || _route != route) {
      _observer?.unsubscribe(this);
      _observer = center?.routeObserver;
      _route = route is PageRoute<dynamic> ? route : null;
      if (_route != null) _observer?.subscribe(this, _route!);
    }
    quotaController.setVisible(this, route?.isCurrent ?? true);
  }

  @override
  void didPush() => quotaController.setVisible(this, true);
  @override
  void didPopNext() => quotaController.setVisible(this, true);
  @override
  void didPushNext() => quotaController.setVisible(this, false);
  @override
  void didPop() => quotaController.setVisible(this, false);
  @override
  void dispose() {
    _observer?.unsubscribe(this);
    quotaController.setVisible(this, false);
    super.dispose();
  }
}
