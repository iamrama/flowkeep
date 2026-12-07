import 'dart:async';

import 'package:flutter/widgets.dart';

import '../api/flow_keep.dart';

/// Flushes pending autosaves when the app loses focus.
///
/// This is best effort: the OS may kill a process without any callback, so
/// committed checkpoints remain the only source of truth.
class FlowKeepLifecycleObserver with WidgetsBindingObserver {
  FlowKeepLifecycleObserver(this.flowKeep);

  final FlowKeep flowKeep;

  void attach() => WidgetsBinding.instance.addObserver(this);
  void detach() => WidgetsBinding.instance.removeObserver(this);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      unawaited(flowKeep.flushPending());
    }
  }
}
