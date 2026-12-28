import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../platform/service_bridge.dart';
import '../../state/app_state.dart';

/// Uygulama öne geldiğinde gün, saat dilimi, vakitler ve bildirimler tazelenir;
/// ilk açılışta bildirim izni istenir (Android izni yalnızca bir iki kez sorar).
class NotificationKeeper extends ConsumerStatefulWidget {
  const NotificationKeeper({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<NotificationKeeper> createState() => _NotificationKeeperState();
}

class _NotificationKeeperState extends ConsumerState<NotificationKeeper>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(ServiceBridge.requestNotificationPermission());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(ref.read(homeControllerProvider.notifier).onResumed());
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
