import 'package:flutter/material.dart';

import 'package:dvfoto_app/features/foto_campo/presentation/field_photo_municipality_page.dart';
import 'package:dvfoto_app/features/gestion/presentation/gestion_page.dart';
import 'package:dvfoto_app/shared/widgets/menu_button.dart';

class MainMenuPage extends StatelessWidget {
  const MainMenuPage({
    super.key,
    required this.username,
    required this.onLogout,
  });

  final String username;
  final Future<void> Function() onLogout;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Menú principal'), centerTitle: true),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    Icons.dashboard_customize_outlined,
                    size: 72,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Selecciona una opción',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 36),
                  MenuButton(
                    icon: Icons.folder_copy_outlined,
                    label: 'Gestión',
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => GestionPage(username: username),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 18),
                  MenuButton(
                    icon: Icons.add_a_photo_outlined,
                    label: 'Foto de Campo',
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              FieldPhotoMunicipalityPage(username: username),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 18),
                  MenuButton(
                    icon: Icons.logout_rounded,
                    label: 'Cerrar sesión',
                    onPressed: () async {
                      final shouldLogout = await showDialog<bool>(
                        context: context,
                        builder: (context) {
                          return AlertDialog(
                            title: const Text('Cerrar sesión'),
                            content: const Text(
                              '¿Seguro que quieres cerrar sesión?',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () =>
                                    Navigator.of(context).pop(false),
                                child: const Text('Cancelar'),
                              ),
                              FilledButton(
                                onPressed: () =>
                                    Navigator.of(context).pop(true),
                                child: const Text('Cerrar sesión'),
                              ),
                            ],
                          );
                        },
                      );

                      if (shouldLogout == true) {
                        await onLogout();
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
