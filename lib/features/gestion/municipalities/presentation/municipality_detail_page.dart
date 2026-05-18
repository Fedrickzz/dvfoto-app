import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as path;

import 'package:dvfoto_app/features/foto_campo/data/field_photo_drive_upload_service.dart';
import 'package:dvfoto_app/features/foto_campo/data/field_photo_parcel_remote_state_store.dart';
import 'package:dvfoto_app/features/foto_campo/data/geojson_map_data.dart';
import 'package:dvfoto_app/features/foto_campo/presentation/field_photo_map_page.dart';
import 'package:dvfoto_app/features/gestion/municipalities/data/firebase_municipality_repository.dart';
import 'package:dvfoto_app/features/gestion/municipalities/domain/municipality.dart';
import 'package:dvfoto_app/features/gestion/municipalities/domain/municipality_repository.dart';
import 'package:dvfoto_app/features/gestion/settings/data/app_settings_store.dart';

enum MunicipalityDetailAction { updated, permanentlyDeleted }

class MunicipalityDetailResult {
  const MunicipalityDetailResult({required this.action, this.municipality});

  final MunicipalityDetailAction action;
  final Municipality? municipality;
}

class MunicipalityDetailPage extends StatefulWidget {
  const MunicipalityDetailPage({
    super.key,
    required this.municipality,
    this.municipalityRepository = const FirebaseMunicipalityRepository(),
    this.remoteParcelStateStore = const FieldPhotoParcelRemoteStateStore(),
    this.driveUploadService = const FieldPhotoDriveUploadService(),
  });

  final Municipality municipality;
  final MunicipalityRepository municipalityRepository;
  final FieldPhotoParcelRemoteStateStore remoteParcelStateStore;
  final FieldPhotoDriveUploadService driveUploadService;

  @override
  State<MunicipalityDetailPage> createState() => _MunicipalityDetailPageState();
}

class _MunicipalityDetailPageState extends State<MunicipalityDetailPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  bool _isSaving = false;
  bool _isDeleting = false;
  bool _isRestoring = false;
  bool _isDeletingPermanently = false;
  bool _isDownloadingDriveZip = false;
  bool _isDownloadingNoPhotoCsv = false;
  late Future<_MunicipalityPhotoStats> _photoStatsFuture;

  String get _municipalityId =>
      widget.municipality.id ?? widget.municipality.name.toLowerCase();

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.municipality.name);
    _photoStatsFuture = _loadPhotoStats();
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _saveMunicipality() async {
    if (_isSaving || !_formKey.currentState!.validate()) {
      return;
    }

    final updatedMunicipality = widget.municipality.copyWith(
      name: _nameController.text.trim(),
    );

    setState(() {
      _isSaving = true;
    });

    await widget.municipalityRepository.updateMunicipality(
      municipalityId: _municipalityId,
      updatedMunicipality: updatedMunicipality,
    );

    if (!mounted) {
      return;
    }

    Navigator.of(context).pop(
      MunicipalityDetailResult(
        action: MunicipalityDetailAction.updated,
        municipality: updatedMunicipality,
      ),
    );
  }

  Future<void> _confirmDeleteMunicipality() async {
    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Eliminar municipio'),
          content: const Text(
            'El municipio dejará de aparecer en Foto de Campo y pasará a Municipios eliminados.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              key: const Key('confirm-delete-municipality-button'),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Eliminar'),
            ),
          ],
        );
      },
    );

    if (shouldDelete == true) {
      await _deleteMunicipality();
    }
  }

  Future<void> _deleteMunicipality() async {
    if (_isDeleting) {
      return;
    }

    final updatedMunicipality = widget.municipality.copyWith(isDeleted: true);

    setState(() {
      _isDeleting = true;
    });

    await widget.municipalityRepository.updateMunicipality(
      municipalityId: _municipalityId,
      updatedMunicipality: updatedMunicipality,
    );

    if (!mounted) {
      return;
    }

    Navigator.of(context).pop(
      MunicipalityDetailResult(
        action: MunicipalityDetailAction.updated,
        municipality: updatedMunicipality,
      ),
    );
  }

  Future<void> _restoreMunicipality() async {
    if (_isRestoring) {
      return;
    }

    final updatedMunicipality = widget.municipality.copyWith(isDeleted: false);

    setState(() {
      _isRestoring = true;
    });

    await widget.municipalityRepository.updateMunicipality(
      municipalityId: _municipalityId,
      updatedMunicipality: updatedMunicipality,
    );

    if (!mounted) {
      return;
    }

    Navigator.of(context).pop(
      MunicipalityDetailResult(
        action: MunicipalityDetailAction.updated,
        municipality: updatedMunicipality,
      ),
    );
  }

  Future<void> _confirmPermanentDelete() async {
    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Borrar definitivamente'),
          content: Text(
            'Esta acción no se puede deshacer. Se borrará definitivamente "${widget.municipality.name}" y su archivo asociado ${widget.municipality.geoJsonFileName}.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              key: const Key('confirm-permanent-delete-municipality-button'),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Borrar definitivamente'),
            ),
          ],
        );
      },
    );

    if (shouldDelete == true) {
      await _deleteMunicipalityPermanently();
    }
  }

  Future<void> _deleteMunicipalityPermanently() async {
    if (_isDeletingPermanently) {
      return;
    }

    setState(() {
      _isDeletingPermanently = true;
    });

    await widget.municipalityRepository.deleteMunicipalityPermanently(
      _municipalityId,
    );

    if (!mounted) {
      return;
    }

    Navigator.of(context).pop(
      const MunicipalityDetailResult(
        action: MunicipalityDetailAction.permanentlyDeleted,
      ),
    );
  }

  Future<_MunicipalityPhotoStats> _loadPhotoStats() async {
    final parcels = await _loadMunicipalityParcels();
    final remoteStates = await widget.remoteParcelStateStore
        .loadViewedStates(municipalityId: _municipalityId)
        .catchError((_) => const <RemoteParcelViewedState>[]);
    final photographedParcelIds = remoteStates
        .where((state) => state.hasPhotos)
        .map((state) => state.parcelId)
        .toSet();
    final parcelsWithoutPhoto = parcels
        .where((parcel) => !photographedParcelIds.contains(parcel.id))
        .toList(growable: false);

    return _MunicipalityPhotoStats(
      totalParcels: widget.municipality.parcelCount > 0
          ? widget.municipality.parcelCount
          : parcels.length,
      totalPhotos: remoteStates.fold<int>(
        0,
        (total, state) => total + state.photoCount,
      ),
      parcelsWithoutPhoto: parcelsWithoutPhoto,
    );
  }

  Future<List<_MunicipalityParcelExportItem>> _loadMunicipalityParcels() async {
    final content = await _loadGeoJsonContent();
    if (content == null || content.trim().isEmpty) {
      return const [];
    }

    final mapData = parseGeoJsonMapData(content);
    return mapData.polygons
        .map(
          (parcel) => _MunicipalityParcelExportItem(
            id: parcel.id,
            refcat: parcel.refcat.trim().isEmpty ? parcel.id : parcel.refcat,
          ),
        )
        .toList(growable: false);
  }

  Future<String?> _loadGeoJsonContent() async {
    final cachedContent = widget.municipality.geoJsonContent;
    if (cachedContent != null && cachedContent.trim().isNotEmpty) {
      return cachedContent;
    }

    final geoJsonPath = widget.municipality.geoJsonPath;
    if (geoJsonPath == null || geoJsonPath.trim().isEmpty) {
      return null;
    }

    final file = File(geoJsonPath);
    if (!await file.exists()) {
      return null;
    }

    return file.readAsString();
  }

  Future<void> _downloadDriveZip() async {
    if (_isDownloadingDriveZip) {
      return;
    }

    setState(() {
      _isDownloadingDriveZip = true;
    });

    try {
      final bytes = await widget.driveUploadService.downloadMunicipalityZip(
        folderName: widget.municipality.name,
      );
      final zipName =
          'fotos-drive-${sanitizeExportFilePart(widget.municipality.name)}.zip';
      await _saveExportFile(fileName: zipName, bytes: bytes, isZip: true);

      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('ZIP descargado: $zipName')));
    } catch (_) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo descargar el ZIP de Drive')),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isDownloadingDriveZip = false;
        });
      }
    }
  }

  Future<void> _downloadNoPhotoCsv(_MunicipalityPhotoStats stats) async {
    if (_isDownloadingNoPhotoCsv) {
      return;
    }

    setState(() {
      _isDownloadingNoPhotoCsv = true;
    });

    try {
      final csvName =
          'parcelas-sin-foto-${sanitizeExportFilePart(widget.municipality.name)}.csv';
      await _saveExportFile(
        fileName: csvName,
        bytes: Uint8List.fromList(
          utf8.encode(_buildParcelsWithoutPhotosCsv(stats.parcelsWithoutPhoto)),
        ),
        isZip: false,
      );

      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('CSV descargado: $csvName')));
    } catch (_) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo descargar el CSV')),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isDownloadingNoPhotoCsv = false;
        });
      }
    }
  }

  Future<void> _saveExportFile({
    required String fileName,
    required Uint8List bytes,
    required bool isZip,
  }) async {
    final username = Firebase.apps.isEmpty
        ? ''
        : FirebaseAuth.instance.currentUser?.email ?? '';
    final settings = await AppSettingsStore(username: username).loadSettings();
    final exportDirectoryPath = isZip
        ? settings.driveExportDirectoryPath
        : settings.noPhotoCsvExportDirectoryPath;
    final exportsDirectory = await resolveLocalPhotoExportDirectory(
      exportDirectoryPath,
    );

    if (isZip && shouldUseAndroidPublicStorageExport(exportsDirectory.path)) {
      await saveZipToAndroidPublicDirectory(
        fileName: fileName,
        relativeDirectoryPath: androidPublicRelativePath(exportsDirectory.path),
        bytes: bytes,
      );
      return;
    }

    await exportsDirectory.create(recursive: true);
    await File(
      path.join(exportsDirectory.path, fileName),
    ).writeAsBytes(bytes, flush: true);
  }

  String _buildParcelsWithoutPhotosCsv(
    List<_MunicipalityParcelExportItem> parcels,
  ) {
    final buffer = StringBuffer('refcat\n');
    for (final parcel in parcels) {
      buffer.writeln(csvCell(parcel.refcat));
    }
    return buffer.toString();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Municipio')),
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
                    widget.municipality.isDeleted
                        ? 'Municipio eliminado'
                        : 'Editar municipio',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _nameController,
                    textInputAction: TextInputAction.done,
                    onFieldSubmitted: (_) => _saveMunicipality(),
                    decoration: const InputDecoration(
                      labelText: 'Nombre del municipio',
                      prefixIcon: Icon(Icons.location_city_outlined),
                    ),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Introduce el nombre';
                      }

                      return null;
                    },
                  ),
                  const SizedBox(height: 24),
                  if (!widget.municipality.isDeleted) ...[
                    _PhotoParcelsSection(
                      statsFuture: _photoStatsFuture,
                      isDownloadingDriveZip: _isDownloadingDriveZip,
                      isDownloadingNoPhotoCsv: _isDownloadingNoPhotoCsv,
                      onDownloadDriveZip: _downloadDriveZip,
                      onDownloadNoPhotoCsv: _downloadNoPhotoCsv,
                    ),
                    const SizedBox(height: 24),
                  ],
                  if (!widget.municipality.isDeleted) ...[
                    ElevatedButton.icon(
                      key: const Key('save-municipality-button'),
                      onPressed: _isSaving ? null : _saveMunicipality,
                      icon: const Icon(Icons.save_outlined),
                      label: Text(
                        _isSaving ? 'Guardando...' : 'Guardar cambios',
                      ),
                    ),
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      key: const Key('delete-municipality-button'),
                      onPressed: _isDeleting
                          ? null
                          : _confirmDeleteMunicipality,
                      icon: const Icon(Icons.delete_outline),
                      label: Text(
                        _isDeleting ? 'Eliminando...' : 'Eliminar municipio',
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Theme.of(context).colorScheme.error,
                        minimumSize: const Size.fromHeight(64),
                        side: BorderSide(
                          color: Theme.of(context).colorScheme.error,
                        ),
                        textStyle: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ] else ...[
                    ElevatedButton.icon(
                      key: const Key('restore-municipality-button'),
                      onPressed: _isRestoring ? null : _restoreMunicipality,
                      icon: const Icon(Icons.restore_outlined),
                      label: Text(
                        _isRestoring ? 'Restaurando...' : 'Restaurar',
                      ),
                    ),
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      key: const Key('permanent-delete-municipality-button'),
                      onPressed: _isDeletingPermanently
                          ? null
                          : _confirmPermanentDelete,
                      icon: const Icon(Icons.delete_forever_outlined),
                      label: Text(
                        _isDeletingPermanently
                            ? 'Borrando...'
                            : 'Borrar definitivamente',
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Theme.of(context).colorScheme.error,
                        minimumSize: const Size.fromHeight(64),
                        side: BorderSide(
                          color: Theme.of(context).colorScheme.error,
                        ),
                        textStyle: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PhotoParcelsSection extends StatelessWidget {
  const _PhotoParcelsSection({
    required this.statsFuture,
    required this.isDownloadingDriveZip,
    required this.isDownloadingNoPhotoCsv,
    required this.onDownloadDriveZip,
    required this.onDownloadNoPhotoCsv,
  });

  final Future<_MunicipalityPhotoStats> statsFuture;
  final bool isDownloadingDriveZip;
  final bool isDownloadingNoPhotoCsv;
  final VoidCallback onDownloadDriveZip;
  final ValueChanged<_MunicipalityPhotoStats> onDownloadNoPhotoCsv;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_MunicipalityPhotoStats>(
      future: statsFuture,
      builder: (context, snapshot) {
        final stats = snapshot.data;
        final isLoading = snapshot.connectionState != ConnectionState.done;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Fotos parcelas',
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            Text('Total parcelas: ${stats?.totalParcels ?? '-'}'),
            const SizedBox(height: 8),
            Text('Total fotos: ${stats?.totalPhotos ?? '-'}'),
            const SizedBox(height: 8),
            Text(
              'Parcelas sin foto: ${stats?.parcelsWithoutPhoto.length ?? '-'}',
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const Key('download-drive-photos-zip-button'),
              onPressed: isDownloadingDriveZip ? null : onDownloadDriveZip,
              icon: const Icon(Icons.cloud_download_outlined),
              label: Text(
                isDownloadingDriveZip
                    ? 'Descargando...'
                    : 'Descargar fotos Drive ZIP',
              ),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              key: const Key('download-no-photo-csv-button'),
              onPressed: isLoading || stats == null || isDownloadingNoPhotoCsv
                  ? null
                  : () => onDownloadNoPhotoCsv(stats),
              icon: const Icon(Icons.table_view_outlined),
              label: Text(
                isDownloadingNoPhotoCsv
                    ? 'Descargando...'
                    : 'Descargar sin foto CSV',
              ),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _MunicipalityPhotoStats {
  const _MunicipalityPhotoStats({
    required this.totalParcels,
    required this.totalPhotos,
    required this.parcelsWithoutPhoto,
  });

  final int totalParcels;
  final int totalPhotos;
  final List<_MunicipalityParcelExportItem> parcelsWithoutPhoto;
}

class _MunicipalityParcelExportItem {
  const _MunicipalityParcelExportItem({required this.id, required this.refcat});

  final String id;
  final String refcat;
}
