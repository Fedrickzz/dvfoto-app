import 'package:flutter/material.dart';

import 'package:dvfoto_app/features/gestion/municipalities/data/firebase_municipality_repository.dart';
import 'package:dvfoto_app/features/gestion/municipalities/domain/municipality.dart';
import 'package:dvfoto_app/features/gestion/municipalities/domain/municipality_repository.dart';
import 'package:dvfoto_app/features/gestion/municipalities/presentation/municipality_management_page.dart';
import 'package:dvfoto_app/features/gestion/settings/presentation/settings_page.dart';
import 'package:dvfoto_app/features/gestion/users/presentation/user_management_page.dart';
import 'package:dvfoto_app/shared/widgets/menu_button.dart';

class GestionPage extends StatefulWidget {
  const GestionPage({
    super.key,
    this.username = '',
    this.municipalityRepository = const FirebaseMunicipalityRepository(),
  });

  final String username;
  final MunicipalityRepository municipalityRepository;

  @override
  State<GestionPage> createState() => _GestionPageState();
}

class _GestionPageState extends State<GestionPage> {
  final List<Municipality> _municipalities = [];
  bool _isLoadingMunicipalities = true;

  @override
  void initState() {
    super.initState();
    _loadMunicipalities();
  }

  Future<void> _loadMunicipalities() async {
    final municipalities = await widget.municipalityRepository
        .loadMunicipalities();
    if (!mounted) {
      return;
    }

    setState(() {
      _municipalities
        ..clear()
        ..addAll(municipalities);
      _isLoadingMunicipalities = false;
    });
  }

  Future<Municipality> _addMunicipality(Municipality municipality) async {
    final savedMunicipality = await widget.municipalityRepository
        .createMunicipality(municipality);

    if (!mounted) {
      return savedMunicipality;
    }

    setState(() {
      _municipalities.add(savedMunicipality);
    });

    return savedMunicipality;
  }

  Future<void> _updateMunicipality(Municipality municipality) async {
    final updatedMunicipalities = _municipalities
        .map((currentMunicipality) {
          if (currentMunicipality.id != null &&
              municipality.id != null &&
              currentMunicipality.id == municipality.id) {
            return municipality;
          }

          if (currentMunicipality.id != null || municipality.id != null) {
            return currentMunicipality;
          }

          if (currentMunicipality.geoJsonFileName ==
                  municipality.geoJsonFileName &&
              currentMunicipality.geoJsonPath == municipality.geoJsonPath) {
            return municipality;
          }

          return currentMunicipality;
        })
        .toList(growable: false);

    if (!mounted) {
      return;
    }

    setState(() {
      _municipalities
        ..clear()
        ..addAll(updatedMunicipalities);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Gestión'), centerTitle: true),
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
                    Icons.admin_panel_settings_outlined,
                    size: 72,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Panel de gestión',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 36),
                  MenuButton(
                    icon: Icons.location_city_outlined,
                    label: 'Municipios',
                    onPressed: _isLoadingMunicipalities
                        ? null
                        : () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => MunicipalityManagementPage(
                                  municipalities: _municipalities,
                                  onMunicipalityCreated: _addMunicipality,
                                  onMunicipalityUpdated: _updateMunicipality,
                                  municipalityRepository:
                                      widget.municipalityRepository,
                                ),
                              ),
                            );
                            await _loadMunicipalities();
                          },
                  ),
                  const SizedBox(height: 18),
                  MenuButton(
                    icon: Icons.people_alt_outlined,
                    label: 'Usuarios',
                    onPressed: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const UserManagementPage(),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 18),
                  MenuButton(
                    icon: Icons.settings_outlined,
                    label: 'Ajustes',
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              SettingsPage(username: widget.username),
                        ),
                      );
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

  // ignore: unused_element
  void _showPendingMessage(BuildContext context, String section) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$section estará disponible pronto')),
    );
  }
}
