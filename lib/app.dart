import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import 'controllers/app_controller.dart';
import 'core/theme/app_theme.dart';
import 'core/utils/app_constants.dart';

class UrbanSignsApp extends StatelessWidget {
  const UrbanSignsApp({super.key, required this.router});

  final GoRouter router;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      title: AppConstants.appName,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: app.darkMode ? ThemeMode.dark : ThemeMode.light,
      routerConfig: router,
    );
  }
}
