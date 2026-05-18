import 'dart:async';

import 'package:flutter/material.dart';

import 'package:dvfoto_app/features/gestion/users/data/user_directory_repository.dart';
import 'package:dvfoto_app/features/gestion/users/domain/app_user.dart';
import 'package:dvfoto_app/features/gestion/users/presentation/widgets/user_list_item.dart';
import 'package:dvfoto_app/shared/widgets/empty_state.dart';

class UserManagementPage extends StatefulWidget {
  const UserManagementPage({
    super.key,
    this.initialUsers = const [],
    this.userDirectoryRepository = const UserDirectoryRepository(),
  });

  final List<AppUser> initialUsers;
  final UserDirectoryRepository userDirectoryRepository;

  @override
  State<UserManagementPage> createState() => _UserManagementPageState();
}

class _UserManagementPageState extends State<UserManagementPage> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  late List<AppUser> _users;
  StreamSubscription<List<AppUser>>? _usersSubscription;
  bool _hidePassword = true;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _users = [...widget.initialUsers];
    _watchUsers();
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _usersSubscription?.cancel();
    super.dispose();
  }

  void _watchUsers() {
    _usersSubscription = widget.userDirectoryRepository.watchUsers().listen((
      users,
    ) {
      if (!mounted) {
        return;
      }

      setState(() {
        _users = [...users];
      });
    });
  }

  Future<void> _createUser() async {
    if (_isSaving || !_formKey.currentState!.validate()) {
      return;
    }

    final user = AppUser(
      email: _emailController.text.trim(),
      password: _passwordController.text,
    );

    setState(() {
      _isSaving = true;
    });

    try {
      final createdUser = await widget.userDirectoryRepository.createUser(user);

      if (!mounted) {
        return;
      }

      _emailController.clear();
      _passwordController.clear();
      FocusScope.of(context).unfocus();

      setState(() {
        final index = _users.indexWhere(
          (currentUser) =>
              currentUser.email.toLowerCase() == user.email.toLowerCase(),
        );
        if (index == -1) {
          _users.add(createdUser);
        } else {
          _users[index] = createdUser;
        }
        _users.sort(
          (a, b) => a.email.toLowerCase().compareTo(b.email.toLowerCase()),
        );
      });

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Usuario creado')));
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Gestión de usuarios')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Crear usuario',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _emailController,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Email',
                      prefixIcon: Icon(Icons.email_outlined),
                    ),
                    validator: (value) {
                      final email = value?.trim() ?? '';
                      if (email.isEmpty) {
                        return 'Introduce el email';
                      }
                      if (!email.contains('@') || !email.contains('.')) {
                        return 'Introduce un email válido';
                      }
                      final alreadyExists = _users.any(
                        (user) =>
                            user.email.toLowerCase() == email.toLowerCase(),
                      );
                      if (alreadyExists) {
                        return 'Este email ya existe';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _passwordController,
                    obscureText: _hidePassword,
                    onFieldSubmitted: (_) => _createUser(),
                    decoration: InputDecoration(
                      labelText: 'Contraseña',
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(
                        tooltip: _hidePassword
                            ? 'Mostrar contraseña'
                            : 'Ocultar contraseña',
                        onPressed: () {
                          setState(() {
                            _hidePassword = !_hidePassword;
                          });
                        },
                        icon: Icon(
                          _hidePassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                    ),
                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return 'Introduce la contraseña';
                      }
                      if (value.length < 6) {
                        return 'Mínimo 6 caracteres';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 24),
                  ElevatedButton.icon(
                    key: const Key('create-user-button'),
                    onPressed: _isSaving ? null : _createUser,
                    icon: const Icon(Icons.person_add_alt_1_outlined),
                    label: Text(_isSaving ? 'Guardando...' : 'Crear usuario'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 32),
            Text(
              'Usuarios creados',
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            if (_users.isEmpty)
              const EmptyState(message: 'Todavía no hay usuarios creados')
            else
              ..._users.map((user) => UserListItem(user: user)),
          ],
        ),
      ),
    );
  }
}
