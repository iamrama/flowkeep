import 'package:flutter/material.dart';

import 'app/app.dart';
import 'app/services.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    runApp(FlowKeepExampleApp(services: await AppServices.create()));
  } catch (error) {
    runApp(
      MaterialApp(
        home: Scaffold(
          body: Center(child: Text('FlowKeep could not start.\n$error')),
        ),
      ),
    );
  }
}
