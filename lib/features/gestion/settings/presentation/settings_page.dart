import 'dart:io';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';

import 'package:dvfoto_app/features/gestion/settings/data/app_settings_store.dart';
import 'package:dvfoto_app/features/foto_campo/presentation/field_photo_map_page.dart';

enum _ExportDirectoryKind { userPhotos, drivePhotos, noPhotoCsv }

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    this.username = '',
    this.settingsStore = const AppSettingsStore(),
  });

  final String username;
  final AppSettingsStore settingsStore;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final Future<AppSettings> _settingsFuture;
  final _userDisplayNameController = TextEditingController();
  bool _isMapRotationEnabled = false;
  bool _hasLoadedSettings = false;
  bool _isSavingUserDisplayName = false;
  String? _localExportDirectoryPath;
  String? _driveExportDirectoryPath;
  String? _noPhotoCsvExportDirectoryPath;
  String? _defaultExportDirectoryPath;
  int _zipListVersion = 0;
  int _zipFilesFutureVersion = -1;
  String? _zipFilesDirectoryPath;
  Future<List<LocalZipFileInfo>>? _zipFilesFuture;

  @override
  void initState() {
    super.initState();
    _settingsFuture = _settingsStore.loadSettings();
  }

  AppSettingsStore get _settingsStore {
    if (widget.username.trim().isEmpty) {
      return widget.settingsStore;
    }

    return AppSettingsStore(username: widget.username);
  }

  @override
  void dispose() {
    _userDisplayNameController.dispose();
    super.dispose();
  }

  Future<void> _saveUserDisplayName() async {
    final name = _userDisplayNameController.text.trim();
    if (name.isEmpty || _isSavingUserDisplayName) {
      return;
    }

    setState(() {
      _isSavingUserDisplayName = true;
    });
    await _settingsStore.saveUserDisplayName(name);

    if (!mounted) {
      return;
    }

    setState(() {
      _isSavingUserDisplayName = false;
    });
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Nombre guardado')));
  }

  Future<void> _toggleMapRotation(bool value) async {
    setState(() {
      _isMapRotationEnabled = value;
    });
    await _settingsStore.saveMapRotationEnabled(value);
  }

  Future<void> _chooseExportDirectory(_ExportDirectoryKind kind) async {
    final selectedPath = await FilePicker.getDirectoryPath(
      dialogTitle: 'Selecciona carpeta de exportación',
    );
    if (selectedPath == null || !mounted) {
      return;
    }

    final confirmed = await showLocalExportDirectoryConfirmationDialog(
      context: context,
      directoryPath: selectedPath,
    );
    if (confirmed != true || !mounted) {
      return;
    }

    setState(() {
      _setExportDirectoryPath(kind, selectedPath);
    });
    await _saveExportDirectoryPath(kind, selectedPath);
  }

  Future<void> _useDefaultExportDirectory(_ExportDirectoryKind kind) async {
    setState(() {
      _setExportDirectoryPath(kind, null);
    });
    await _clearExportDirectoryPath(kind);
  }

  Future<void> _chooseLocalExportDirectory() {
    return _chooseExportDirectory(_ExportDirectoryKind.userPhotos);
  }

  Future<void> _useDefaultLocalExportDirectory() {
    return _useDefaultExportDirectory(_ExportDirectoryKind.userPhotos);
  }

  void _setExportDirectoryPath(_ExportDirectoryKind kind, String? path) {
    switch (kind) {
      case _ExportDirectoryKind.userPhotos:
        _localExportDirectoryPath = path;
        _zipListVersion += 1;
        break;
      case _ExportDirectoryKind.drivePhotos:
        _driveExportDirectoryPath = path;
        break;
      case _ExportDirectoryKind.noPhotoCsv:
        _noPhotoCsvExportDirectoryPath = path;
        break;
    }
  }

  Future<void> _saveExportDirectoryPath(
    _ExportDirectoryKind kind,
    String path,
  ) {
    switch (kind) {
      case _ExportDirectoryKind.userPhotos:
        return _settingsStore.saveLocalExportDirectoryPath(path);
      case _ExportDirectoryKind.drivePhotos:
        return _settingsStore.saveDriveExportDirectoryPath(path);
      case _ExportDirectoryKind.noPhotoCsv:
        return _settingsStore.saveNoPhotoCsvExportDirectoryPath(path);
    }
  }

  Future<void> _clearExportDirectoryPath(_ExportDirectoryKind kind) {
    switch (kind) {
      case _ExportDirectoryKind.userPhotos:
        return _settingsStore.clearLocalExportDirectoryPath();
      case _ExportDirectoryKind.drivePhotos:
        return _settingsStore.clearDriveExportDirectoryPath();
      case _ExportDirectoryKind.noPhotoCsv:
        return _settingsStore.clearNoPhotoCsvExportDirectoryPath();
    }
  }

  Future<String> _loadDefaultExportDirectoryPath() async {
    final directory = await resolveLocalPhotoExportDirectory(null);
    return directory.path;
  }

  Future<List<LocalZipFileInfo>> _zipFilesFutureFor(String directoryPath) {
    if (_zipFilesFuture == null ||
        _zipFilesDirectoryPath != directoryPath ||
        _zipFilesFutureVersion != _zipListVersion) {
      _zipFilesDirectoryPath = directoryPath;
      _zipFilesFutureVersion = _zipListVersion;
      _zipFilesFuture = listLocalExportZipFiles(directoryPath);
    }

    return _zipFilesFuture!;
  }

  Future<void> _shareLocalZip(LocalZipFileInfo zipFile) async {
    try {
      await shareExportedZip(zipFile.file);
    } catch (_) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo compartir el ZIP')),
      );
    }
  }

  String? _exportDirectoryPath(_ExportDirectoryKind kind) {
    switch (kind) {
      case _ExportDirectoryKind.userPhotos:
        return _localExportDirectoryPath;
      case _ExportDirectoryKind.drivePhotos:
        return _driveExportDirectoryPath;
      case _ExportDirectoryKind.noPhotoCsv:
        return _noPhotoCsvExportDirectoryPath;
    }
  }

  Widget _buildExportDirectorySection({
    required _ExportDirectoryKind kind,
    required String title,
    required IconData icon,
    required Future<String?> defaultExportDirectoryFuture,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FutureBuilder<String?>(
          future: defaultExportDirectoryFuture,
          builder: (context, defaultSnapshot) {
            if (defaultSnapshot.hasData) {
              _defaultExportDirectoryPath = defaultSnapshot.data;
            }

            final currentPath =
                _exportDirectoryPath(kind) ??
                defaultSnapshot.data ??
                'Downloads/DVFoto';

            return ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(icon),
              title: Text(title),
              subtitle: Text(
                currentPath,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            );
          },
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            FilledButton.icon(
              onPressed: () => _chooseExportDirectory(kind),
              icon: const Icon(Icons.drive_folder_upload_outlined),
              label: const Text('Elegir lugar'),
            ),
            OutlinedButton.icon(
              onPressed: _exportDirectoryPath(kind) == null
                  ? null
                  : () => _useDefaultExportDirectory(kind),
              icon: const Icon(Icons.download_outlined),
              label: const Text('Usar Descargas'),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _confirmDeleteLocalZip(LocalZipFileInfo zipFile) async {
    final shouldDelete = await showDeleteLocalZipConfirmationDialog(
      context: context,
      fileName: zipFile.name,
    );
    if (shouldDelete != true) {
      return;
    }

    try {
      await zipFile.file.delete();
      if (!mounted) {
        return;
      }

      setState(() {
        _zipListVersion += 1;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('ZIP eliminado')));
    } catch (_) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo eliminar el ZIP')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Ajustes'), centerTitle: true),
      body: SafeArea(
        child: FutureBuilder<AppSettings>(
          future: _settingsFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }

            if (!_hasLoadedSettings) {
              _isMapRotationEnabled =
                  snapshot.data?.isMapRotationEnabled ?? false;
              _localExportDirectoryPath =
                  snapshot.data?.localExportDirectoryPath;
              _driveExportDirectoryPath =
                  snapshot.data?.driveExportDirectoryPath;
              _noPhotoCsvExportDirectoryPath =
                  snapshot.data?.noPhotoCsvExportDirectoryPath;
              _userDisplayNameController.text =
                  snapshot.data?.userDisplayName ??
                  defaultUserDisplayName(widget.username);
              _hasLoadedSettings = true;
            }

            final defaultExportDirectoryFuture =
                _defaultExportDirectoryPath == null
                ? _loadDefaultExportDirectoryPath()
                : Future.value(_defaultExportDirectoryPath);

            return ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Text(
                  'Usuario',
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('user-display-name-field'),
                  controller: _userDisplayNameController,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _saveUserDisplayName(),
                  decoration: InputDecoration(
                    labelText: 'Nombre',
                    helperText: widget.username.isEmpty
                        ? null
                        : 'Email: ${widget.username}',
                    prefixIcon: const Icon(Icons.person_outline),
                  ),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    key: const Key('save-user-display-name-button'),
                    onPressed: _isSavingUserDisplayName
                        ? null
                        : _saveUserDisplayName,
                    icon: const Icon(Icons.save_outlined),
                    label: Text(
                      _isSavingUserDisplayName ? 'Guardando...' : 'Guardar',
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                const Divider(height: 1),
                const SizedBox(height: 24),
                Text(
                  'Mapa',
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.screen_rotation_alt_outlined),
                  title: const Text('Rotación del mapa'),
                  subtitle: const Text('Permite rotar el mapa.'),
                  value: _isMapRotationEnabled,
                  onChanged: _toggleMapRotation,
                ),
                const SizedBox(height: 24),
                const Divider(height: 1),
                const SizedBox(height: 24),
                Text(
                  'Exportación local',
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                Text(
                  'Fotos usuario',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                FutureBuilder<String?>(
                  future: defaultExportDirectoryFuture,
                  builder: (context, defaultSnapshot) {
                    if (defaultSnapshot.hasData) {
                      _defaultExportDirectoryPath = defaultSnapshot.data;
                    }

                    final currentPath =
                        _localExportDirectoryPath ??
                        defaultSnapshot.data ??
                        'Downloads/DVFoto';

                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.folder_outlined),
                      title: const Text('Carpeta de exportación'),
                      subtitle: Text(
                        currentPath,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  },
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    FilledButton.icon(
                      onPressed: _chooseLocalExportDirectory,
                      icon: const Icon(Icons.drive_folder_upload_outlined),
                      label: const Text('Elegir lugar'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _localExportDirectoryPath == null
                          ? null
                          : _useDefaultLocalExportDirectory,
                      icon: const Icon(Icons.download_outlined),
                      label: const Text('Usar Descargas'),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                _buildExportDirectorySection(
                  kind: _ExportDirectoryKind.drivePhotos,
                  title: 'Fotos Google Drive',
                  icon: Icons.cloud_download_outlined,
                  defaultExportDirectoryFuture: defaultExportDirectoryFuture,
                ),
                const SizedBox(height: 24),
                _buildExportDirectorySection(
                  kind: _ExportDirectoryKind.noPhotoCsv,
                  title: 'Parcelas sin Foto CSV',
                  icon: Icons.table_chart_outlined,
                  defaultExportDirectoryFuture: defaultExportDirectoryFuture,
                ),
                const SizedBox(height: 24),
                const Divider(height: 1),
                const SizedBox(height: 24),
                Text(
                  'ZIP en local',
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                FutureBuilder<String?>(
                  future: defaultExportDirectoryFuture,
                  builder: (context, defaultSnapshot) {
                    final currentPath =
                        _localExportDirectoryPath ??
                        defaultSnapshot.data ??
                        _defaultExportDirectoryPath;
                    if (currentPath == null || currentPath.trim().isEmpty) {
                      return const ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.folder_zip_outlined),
                        title: Text('No hay carpeta de exportación'),
                      );
                    }

                    return FutureBuilder<List<LocalZipFileInfo>>(
                      future: _zipFilesFutureFor(currentPath),
                      builder: (context, zipSnapshot) {
                        if (zipSnapshot.connectionState !=
                            ConnectionState.done) {
                          return const Padding(
                            padding: EdgeInsets.symmetric(vertical: 16),
                            child: Text('Cargando ZIP locales...'),
                          );
                        }

                        final zipFiles =
                            zipSnapshot.data ?? const <LocalZipFileInfo>[];
                        if (zipFiles.isEmpty) {
                          return const ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.folder_zip_outlined),
                            title: Text('No hay ZIP locales'),
                            subtitle: Text(
                              'Los ZIP exportados apareceran aqui.',
                            ),
                          );
                        }

                        return Column(
                          children: [
                            for (final zipFile in zipFiles)
                              Card(
                                margin: const EdgeInsets.only(bottom: 10),
                                child: ListTile(
                                  leading: const Icon(
                                    Icons.folder_zip_outlined,
                                  ),
                                  title: Text(
                                    zipFile.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    '${formatStorageBytes(zipFile.sizeBytes)} - ${formatLocalZipModifiedAt(zipFile.modifiedAt)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  trailing: Wrap(
                                    spacing: 4,
                                    children: [
                                      IconButton(
                                        tooltip: 'Compartir',
                                        onPressed: () =>
                                            _shareLocalZip(zipFile),
                                        icon: const Icon(Icons.share_outlined),
                                      ),
                                      IconButton(
                                        tooltip: 'Eliminar',
                                        onPressed: () =>
                                            _confirmDeleteLocalZip(zipFile),
                                        icon: const Icon(Icons.delete_outline),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    );
                  },
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class LocalZipFileInfo {
  const LocalZipFileInfo({
    required this.file,
    required this.name,
    required this.sizeBytes,
    required this.modifiedAt,
  });

  final File file;
  final String name;
  final int sizeBytes;
  final DateTime modifiedAt;
}

Future<List<LocalZipFileInfo>> listLocalExportZipFiles(
  String directoryPath,
) async {
  final directory = Directory(directoryPath);
  if (!await directory.exists()) {
    return const [];
  }

  final zipFiles = <LocalZipFileInfo>[];
  await for (final entity in directory.list(followLinks: false)) {
    if (entity is! File || !entity.path.toLowerCase().endsWith('.zip')) {
      continue;
    }

    final stat = await entity.stat();
    zipFiles.add(
      LocalZipFileInfo(
        file: entity,
        name: entity.uri.pathSegments.isEmpty
            ? entity.path
            : Uri.decodeComponent(entity.uri.pathSegments.last),
        sizeBytes: stat.size,
        modifiedAt: stat.modified,
      ),
    );
  }

  zipFiles.sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
  return zipFiles;
}

String formatLocalZipModifiedAt(DateTime value) {
  final local = value.toLocal();
  String twoDigits(int input) => input.toString().padLeft(2, '0');
  return '${twoDigits(local.day)}/${twoDigits(local.month)}/${local.year} '
      '${twoDigits(local.hour)}:${twoDigits(local.minute)}';
}

Future<bool?> showDeleteLocalZipConfirmationDialog({
  required BuildContext context,
  required String fileName,
}) {
  return showDialog<bool>(
    context: context,
    builder: (context) {
      return AlertDialog(
        title: const Text('Eliminar ZIP'),
        content: Text('Se eliminara "$fileName" del almacenamiento local.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            key: const Key('confirm-delete-local-zip-button'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Eliminar'),
          ),
        ],
      );
    },
  );
}

enum ExportDirectoryAccessType { public, private }

ExportDirectoryAccessType exportDirectoryAccessType(String directoryPath) {
  final normalized = directoryPath.replaceAll('\\', '/').toLowerCase();
  if (normalized.contains('/data/user/') ||
      normalized.contains('/data/data/') ||
      normalized.contains('/android/data/')) {
    return ExportDirectoryAccessType.private;
  }

  return ExportDirectoryAccessType.public;
}

Future<bool?> showLocalExportDirectoryConfirmationDialog({
  required BuildContext context,
  required String directoryPath,
}) {
  final accessType = exportDirectoryAccessType(directoryPath);
  final isPublic = accessType == ExportDirectoryAccessType.public;

  return showDialog<bool>(
    context: context,
    builder: (context) {
      return AlertDialog(
        title: Text(isPublic ? 'Carpeta pública' : 'Carpeta privada'),
        content: Text(
          isPublic
              ? 'La carpeta seleccionada es pública. Podrás ver el ZIP desde Archivos, Downloads u otras apps con acceso a esa carpeta.'
              : 'La carpeta seleccionada parece privada de la app. El ZIP se guardará ahí, pero puede no verse desde Archivos u otras apps.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Usar carpeta'),
          ),
        ],
      );
    },
  );
}
