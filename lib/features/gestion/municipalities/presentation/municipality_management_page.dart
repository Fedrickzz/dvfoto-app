import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'package:dvfoto_app/features/gestion/municipalities/data/geojson_parcel_counter.dart';
import 'package:dvfoto_app/features/gestion/municipalities/data/firebase_municipality_repository.dart';
import 'package:dvfoto_app/features/gestion/municipalities/domain/municipality.dart';
import 'package:dvfoto_app/features/gestion/municipalities/domain/municipality_repository.dart';
import 'package:dvfoto_app/features/gestion/municipalities/presentation/municipality_detail_page.dart';
import 'package:dvfoto_app/features/gestion/municipalities/presentation/widgets/municipality_list_item.dart';
import 'package:dvfoto_app/shared/widgets/empty_state.dart';

typedef GeoJsonPicker = Future<SelectedGeoJsonFile?> Function();
typedef MunicipalityCreatedCallback =
    Future<Municipality> Function(Municipality municipality);
typedef MunicipalityUpdatedCallback =
    Future<void> Function(Municipality municipality);

class SelectedGeoJsonFile {
  const SelectedGeoJsonFile({
    required this.name,
    this.path,
    this.content,
    this.parcelCount = 0,
  });

  final String name;
  final String? path;
  final String? content;
  final int parcelCount;
}

class MunicipalityManagementPage extends StatefulWidget {
  const MunicipalityManagementPage({
    super.key,
    required this.municipalities,
    required this.onMunicipalityCreated,
    required this.onMunicipalityUpdated,
    this.municipalityRepository = const FirebaseMunicipalityRepository(),
    this.pickGeoJsonFile = pickGeoJsonWithFilePicker,
  });

  final List<Municipality> municipalities;
  final MunicipalityCreatedCallback onMunicipalityCreated;
  final MunicipalityUpdatedCallback onMunicipalityUpdated;
  final MunicipalityRepository municipalityRepository;
  final GeoJsonPicker pickGeoJsonFile;

  @override
  State<MunicipalityManagementPage> createState() =>
      _MunicipalityManagementPageState();
}

class _MunicipalityManagementPageState
    extends State<MunicipalityManagementPage> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  late final List<Municipality> _municipalities;
  StreamSubscription<List<Municipality>>? _municipalitiesSubscription;
  SelectedGeoJsonFile? _selectedGeoJsonFile;
  bool _isSaving = false;
  bool _isRefreshing = false;
  bool _showCreateForm = false;
  String? _syncError;

  @override
  void initState() {
    super.initState();
    _municipalities = [...widget.municipalities];
    _watchMunicipalities();
  }

  @override
  void dispose() {
    _municipalitiesSubscription?.cancel();
    _nameController.dispose();
    super.dispose();
  }

  void _watchMunicipalities() {
    _municipalitiesSubscription = widget.municipalityRepository
        .watchMunicipalities()
        .listen(
          (municipalities) {
            if (!mounted) {
              return;
            }

            setState(() {
              _municipalities
                ..clear()
                ..addAll(municipalities);
              _syncError = null;
            });
          },
          onError: (Object error) {
            if (!mounted) {
              return;
            }

            setState(() {
              _syncError = error.toString();
            });
          },
        );
  }

  Future<void> _selectGeoJsonFile() async {
    final file = await widget.pickGeoJsonFile();
    if (file == null) {
      return;
    }

    setState(() {
      _selectedGeoJsonFile = file;
    });
  }

  Future<void> _createMunicipality() async {
    if (_isSaving || !_formKey.currentState!.validate()) {
      return;
    }

    final selectedFile = _selectedGeoJsonFile;
    if (selectedFile == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Selecciona un archivo .geojson')),
      );
      return;
    }

    final municipality = Municipality(
      name: _nameController.text.trim(),
      geoJsonFileName: selectedFile.name,
      geoJsonPath: selectedFile.path,
      geoJsonContent: selectedFile.content,
      parcelCount: selectedFile.parcelCount,
    );

    setState(() {
      _isSaving = true;
    });

    final savedMunicipality = await widget.onMunicipalityCreated(municipality);

    if (!mounted) {
      return;
    }

    _nameController.clear();
    setState(() {
      _municipalities.add(savedMunicipality);
      _selectedGeoJsonFile = null;
      _isSaving = false;
      _showCreateForm = false;
    });
    FocusScope.of(context).unfocus();

    final message = savedMunicipality.syncStatus == 'synced'
        ? 'Municipio creado'
        : 'Municipio creado en este dispositivo. Se sincronizará cuando Firebase esté disponible.';

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _refreshMunicipalities() async {
    if (_isRefreshing) {
      return;
    }

    setState(() {
      _isRefreshing = true;
    });

    final municipalities = await widget.municipalityRepository
        .loadMunicipalities();

    if (!mounted) {
      return;
    }

    setState(() {
      _municipalities
        ..clear()
        ..addAll(municipalities);
      _isRefreshing = false;
    });
  }

  Future<void> _openMunicipality(Municipality municipality) async {
    final result = await Navigator.of(context).push<MunicipalityDetailResult>(
      MaterialPageRoute<MunicipalityDetailResult>(
        builder: (_) => MunicipalityDetailPage(
          municipality: municipality,
          municipalityRepository: widget.municipalityRepository,
        ),
      ),
    );

    if (result == null || !mounted) {
      return;
    }

    if (result.action == MunicipalityDetailAction.permanentlyDeleted) {
      _removeMunicipality(municipality);

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Municipio borrado definitivamente')),
      );
      return;
    }

    final updatedMunicipality = result.municipality;
    if (updatedMunicipality == null) {
      return;
    }

    await widget.onMunicipalityUpdated(updatedMunicipality);

    if (!mounted) {
      return;
    }

    _replaceMunicipality(municipality, updatedMunicipality);

    final message = updatedMunicipality.isDeleted
        ? 'Municipio ocultado de Foto de Campo'
        : 'Municipio actualizado';

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void _replaceMunicipality(
    Municipality currentMunicipality,
    Municipality updatedMunicipality,
  ) {
    setState(() {
      final index = _municipalities.indexWhere(
        (municipality) =>
            _isSameMunicipality(municipality, currentMunicipality),
      );

      if (index != -1) {
        _municipalities[index] = updatedMunicipality;
      }
    });
  }

  void _removeMunicipality(Municipality municipalityToRemove) {
    setState(() {
      _municipalities.removeWhere(
        (municipality) =>
            _isSameMunicipality(municipality, municipalityToRemove),
      );
    });
  }

  bool _isSameMunicipality(Municipality a, Municipality b) {
    if (a.id != null && b.id != null) {
      return a.id == b.id;
    }

    return a.name.toLowerCase() == b.name.toLowerCase() &&
        a.geoJsonFileName == b.geoJsonFileName &&
        a.geoJsonPath == b.geoJsonPath;
  }

  @override
  Widget build(BuildContext context) {
    final selectedFileName = _selectedGeoJsonFile?.name;
    final isFirebaseSignedIn =
        Firebase.apps.isNotEmpty && FirebaseAuth.instance.currentUser != null;
    final activeMunicipalities = _municipalities
        .where((municipality) => !municipality.isDeleted)
        .toList(growable: false);
    final deletedMunicipalities = _municipalities
        .where((municipality) => municipality.isDeleted)
        .toList(growable: false);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Gestión de municipios'),
        actions: [
          IconButton(
            tooltip: 'Actualizar',
            onPressed: _isRefreshing ? null : _refreshMunicipalities,
            icon: _isRefreshing
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            if (!isFirebaseSignedIn || _syncError != null) ...[
              _SyncStatusBanner(
                isFirebaseSignedIn: isFirebaseSignedIn,
                syncError: _syncError,
              ),
              const SizedBox(height: 16),
            ],
            ElevatedButton.icon(
              key: const Key('show-create-municipality-form-button'),
              onPressed: () {
                setState(() {
                  _showCreateForm = !_showCreateForm;
                });
              },
              icon: Icon(
                _showCreateForm ? Icons.close_outlined : Icons.add_outlined,
              ),
              label: Text(
                _showCreateForm ? 'Cancelar creación' : 'Crear nuevo municipio',
              ),
            ),
            if (_showCreateForm) ...[
              const SizedBox(height: 24),
              Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Crear municipio',
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _nameController,
                      textInputAction: TextInputAction.done,
                      decoration: const InputDecoration(
                        labelText: 'Nombre del municipio',
                        prefixIcon: Icon(Icons.location_city_outlined),
                      ),
                      validator: (value) {
                        final name = value?.trim() ?? '';
                        if (name.isEmpty) {
                          return 'Introduce el nombre';
                        }

                        final alreadyExists = _municipalities.any(
                          (municipality) =>
                              municipality.name.toLowerCase() ==
                              name.toLowerCase(),
                        );
                        if (alreadyExists) {
                          return 'Este municipio ya existe';
                        }

                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      key: const Key('select-geojson-button'),
                      onPressed: _selectGeoJsonFile,
                      icon: const Icon(Icons.upload_file_outlined),
                      label: Text(selectedFileName ?? 'Seleccionar .geojson'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(64),
                        textStyle: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    ElevatedButton.icon(
                      key: const Key('create-municipality-button'),
                      onPressed: _isSaving ? null : _createMunicipality,
                      icon: const Icon(Icons.add_location_alt_outlined),
                      label: Text(
                        _isSaving ? 'Guardando...' : 'Crear municipio',
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 32),
            Text(
              'Municipios creados',
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            if (activeMunicipalities.isEmpty)
              const EmptyState(message: 'Todavía no hay municipios creados')
            else
              ...activeMunicipalities.map(
                (municipality) => MunicipalityListItem(
                  municipality: municipality,
                  onTap: () => _openMunicipality(municipality),
                ),
              ),
            const SizedBox(height: 32),
            Text(
              'Municipios eliminados',
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            if (deletedMunicipalities.isEmpty)
              const EmptyState(message: 'No hay municipios eliminados')
            else
              ...deletedMunicipalities.map(
                (municipality) => MunicipalityListItem(
                  municipality: municipality,
                  onTap: () => _openMunicipality(municipality),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SyncStatusBanner extends StatelessWidget {
  const _SyncStatusBanner({
    required this.isFirebaseSignedIn,
    required this.syncError,
  });

  final bool isFirebaseSignedIn;
  final String? syncError;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final hasError = syncError != null;
    final backgroundColor = isFirebaseSignedIn && !hasError
        ? colorScheme.primaryContainer
        : colorScheme.errorContainer;
    final foregroundColor = isFirebaseSignedIn && !hasError
        ? colorScheme.onPrimaryContainer
        : colorScheme.onErrorContainer;
    final icon = isFirebaseSignedIn && !hasError
        ? Icons.cloud_done_outlined
        : Icons.cloud_off_outlined;
    final text = hasError
        ? 'Error de sincronización: $syncError'
        : isFirebaseSignedIn
        ? 'Firebase conectado: municipios compartidos'
        : 'Modo local: no se sincroniza con otros dispositivos';

    return DecoratedBox(
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(icon, color: foregroundColor),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  color: foregroundColor,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<SelectedGeoJsonFile?> pickGeoJsonWithFilePicker() async {
  final result = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['geojson'],
    allowMultiple: false,
    withData: true,
  );

  final file = result?.files.single;
  if (file == null || !file.name.toLowerCase().endsWith('.geojson')) {
    return null;
  }

  final content = file.bytes == null ? null : utf8.decode(file.bytes!);
  final parcelCount = content == null ? 0 : countGeoJsonParcels(content);

  return SelectedGeoJsonFile(
    name: file.name,
    path: file.path,
    content: content,
    parcelCount: parcelCount,
  );
}
