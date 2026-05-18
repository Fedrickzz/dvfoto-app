import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'package:dvfoto_app/features/auth/data/auth_service.dart';
import 'package:dvfoto_app/features/auth/data/auth_session_store.dart';
import 'package:dvfoto_app/features/auth/presentation/login_page.dart';
import 'package:dvfoto_app/features/main_menu/presentation/main_menu_page.dart';

class LoginFlow extends StatefulWidget {
  const LoginFlow({
    super.key,
    this.authSessionStore = const AuthSessionStore(),
    this.authService = const AutoAuthService(),
  });

  final AuthSessionStore authSessionStore;
  final AuthService authService;

  @override
  State<LoginFlow> createState() => _LoginFlowState();
}

class _LoginFlowState extends State<LoginFlow> {
  bool _isLoadingSession = true;
  String? _currentUsername;

  @override
  void initState() {
    super.initState();
    _loadSession();
  }

  Future<void> _loadSession() async {
    final session = await widget.authSessionStore.loadSession();
    final username = await _validSessionUsername(session);
    if (!mounted) {
      return;
    }

    setState(() {
      _currentUsername = username;
      _isLoadingSession = false;
    });
  }

  Future<String?> _validSessionUsername(AuthSession? session) async {
    if (session == null) {
      return null;
    }

    if (Firebase.apps.isEmpty) {
      return session.username;
    }

    final firebaseUser = FirebaseAuth.instance.currentUser;
    if (firebaseUser != null) {
      return firebaseUser.email ?? session.username;
    }

    await widget.authSessionStore.clearSession();
    return null;
  }

  Future<void> _login(String username, String password) async {
    final authenticatedUsername = await widget.authService.signIn(
      username: username,
      password: password,
    );
    await widget.authSessionStore.saveSession(authenticatedUsername);
    if (!mounted) {
      return;
    }

    setState(() {
      _currentUsername = authenticatedUsername;
    });
  }

  Future<void> _logout() async {
    await widget.authService.signOut();
    await widget.authSessionStore.clearSession();
    if (!mounted) {
      return;
    }

    setState(() {
      _currentUsername = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoadingSession) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final username = _currentUsername;
    if (username != null) {
      return MainMenuPage(username: username, onLogout: _logout);
    }

    return LoginPage(onLogin: _login);
  }
}
