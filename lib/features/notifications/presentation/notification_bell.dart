import 'package:flutter/material.dart';
import '../../../app/theme/app_theme_extensions.dart';
import '../data/notification_center.dart';
import 'notifications_page.dart';

class NotificationBell extends StatefulWidget {
  const NotificationBell({super.key});
  @override
  State<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends State<NotificationBell> {
  bool _opening = false;
  Future<void> _open(NotificationCenter center) async {
    if (_opening) return;
    _opening = true;
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => NotificationsPage(
            apiClient: center.apiClient,
            onUnreadCountChanged: (_) {},
            refreshSignal: center.signal,
            center: center,
          ),
        ),
      );
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final center = NotificationCenterScope.maybeOf(context);
    if (center == null) return const SizedBox.shrink();
    final count = center.unreadCount;
    final colors = context.ormanColors;
    final theme = Theme.of(context);
    return IconButton(
      key: const Key('tenant-notifications-button'),
      tooltip: 'Notificaciones',
      onPressed: () => _open(center),
      icon: Semantics(
        label: count == 0 ? 'Notificaciones' : '$count notificaciones sin leer',
        child: SizedBox(
          width: 38,
          height: 38,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              const Icon(Icons.notifications_none_rounded),
              if (count > 0)
                Positioned(
                  top: -2,
                  right: -6,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.danger,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: colors.page, width: 1.5),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      child: Text(
                        count >= 9 ? '9+' : '$count',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.accentText,
                          fontWeight: FontWeight.w800,
                          fontSize: 10,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
