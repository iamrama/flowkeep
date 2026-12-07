import 'package:flow_keep/flow_keep.dart';
import 'package:flutter/material.dart';

import '../features/home/home_shell.dart';
import '../features/recovery/interruption_screen.dart';
import 'services.dart';
import 'theme.dart';

class FlowKeepExampleApp extends StatefulWidget {
  const FlowKeepExampleApp({super.key, required this.services});

  final AppServices services;

  @override
  State<FlowKeepExampleApp> createState() => _FlowKeepExampleAppState();
}

class _FlowKeepExampleAppState extends State<FlowKeepExampleApp> {
  late final FlowKeepLifecycleObserver _lifecycle = FlowKeepLifecycleObserver(
    widget.services.flowKeep,
  );

  @override
  void initState() {
    super.initState();
    _lifecycle.attach();
  }

  @override
  void dispose() {
    _lifecycle.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final interrupted = widget.services.interrupted;
    return AppScope(
      services: widget.services,
      child: MaterialApp(
        title: 'FlowKeep Example',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: interrupted == null
            ? const HomeShell()
            : InterruptionScreen(workflowId: interrupted),
      ),
    );
  }
}
