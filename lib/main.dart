import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'package:dvfoto_app/app/dv_foto_app.dart';
import 'package:dvfoto_app/firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = _DvFotoHttpOverrides();
  await _initializeFirebaseIfConfigured();
  runApp(const DvFotoApp());
}

Future<void> _initializeFirebaseIfConfigured() async {
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (_) {
    // Firebase becomes active when platform configuration is present.
  }
}

class _DvFotoHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    client.badCertificateCallback = (certificate, host, port) {
      return host == 'geoserveis.icgc.cat';
    };
    return client;
  }
}
