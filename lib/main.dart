import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logger/logger.dart';
import 'presentation/auth/login_screen.dart';
import 'presentation/theme/app_theme.dart';

/// Logger global — importado pelos módulos que precisam de log.
final log = Logger(printer: PrettyPrinter(methodCount: 0));

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterForegroundTask.initCommunicationPort();
  runApp(const ProviderScope(child: PullseHubApp()));
}

class PullseHubApp extends StatelessWidget {
  const PullseHubApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Pullse Hub',
      debugShowCheckedModeBanner: false,
      theme: UTheme.theme,
      home: const LoginScreen(),
    );
  }
}
