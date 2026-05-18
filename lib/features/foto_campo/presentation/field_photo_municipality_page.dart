import 'package:flutter/material.dart';

import 'package:dvfoto_app/features/foto_campo/presentation/field_photo_map_page.dart';
import 'package:dvfoto_app/features/gestion/municipalities/data/firebase_municipality_repository.dart';
import 'package:dvfoto_app/features/gestion/municipalities/domain/municipality.dart';
import 'package:dvfoto_app/features/gestion/municipalities/domain/municipality_repository.dart';
import 'package:dvfoto_app/shared/widgets/empty_state.dart';

class FieldPhotoMunicipalityPage extends StatefulWidget {
  const FieldPhotoMunicipalityPage({
    super.key,
    required this.username,
    this.municipalityRepository = const FirebaseMunicipalityRepository(),
  });

  final String username;
  final MunicipalityRepository municipalityRepository;

  @override
  State<FieldPhotoMunicipalityPage> createState() =>
      _FieldPhotoMunicipalityPageState();
}

class _FieldPhotoMunicipalityPageState
    extends State<FieldPhotoMunicipalityPage> {
  late final Stream<List<Municipality>> _municipalitiesStream;

  @override
  void initState() {
    super.initState();
    _municipalitiesStream = widget.municipalityRepository
        .watchActiveMunicipalities();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Foto de Campo')),
      body: SafeArea(
        child: StreamBuilder<List<Municipality>>(
          stream: _municipalitiesStream,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Padding(
                padding: const EdgeInsets.all(24),
                child: EmptyState(
                  message: 'No se pudo sincronizar: ${snapshot.error}',
                ),
              );
            }

            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }

            final municipalities = snapshot.data ?? const <Municipality>[];

            if (municipalities.isEmpty) {
              return const Padding(
                padding: EdgeInsets.all(24),
                child: EmptyState(message: 'No hay municipios disponibles'),
              );
            }

            return ListView.separated(
              padding: const EdgeInsets.all(24),
              itemCount: municipalities.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final municipality = municipalities[index];

                return Card(
                  child: ListTile(
                    minVerticalPadding: 18,
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => FieldPhotoMapPage(
                            username: widget.username,
                            municipality: municipality,
                          ),
                        ),
                      );
                    },
                    leading: const CircleAvatar(
                      child: Icon(Icons.location_city_outlined),
                    ),
                    title: Text(
                      municipality.name,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    trailing: const Icon(Icons.chevron_right),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
