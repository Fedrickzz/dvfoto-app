import 'package:flutter/material.dart';

import 'package:dvfoto_app/app/theme/app_theme.dart';
import 'package:dvfoto_app/features/auth/presentation/login_flow.dart';

class DvFotoApp extends StatelessWidget {
  const DvFotoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'DVFotoApp',
      theme: buildAppTheme(),
      home: const LoginFlow(),
    );
  }
}
