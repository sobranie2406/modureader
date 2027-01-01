import 'package:flutter/widgets.dart';
import 'package:modu_reader/utils/log/common.dart';

/// Records page/dialog navigation so the user-visible action path can be
/// reconstructed from the application log.
class LogRouteObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    _record('push', route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    _record('pop', route);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    if (newRoute != null) _record('replace', newRoute);
  }

  void _record(String action, Route<dynamic> route) {
    final name = route.settings.name;
    final label =
        (name == null || name.isEmpty) ? route.runtimeType.toString() : name;
    AnxLog.info('Navigation: $action $label');
  }
}

final logRouteObserver = LogRouteObserver();
