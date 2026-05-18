import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import 'package:dvfoto_app/features/foto_campo/data/field_photo_cartography_download_store.dart';
import 'package:dvfoto_app/features/foto_campo/data/field_photo_cartography_cache_service.dart';
import 'package:dvfoto_app/features/foto_campo/data/field_photo_drive_upload_service.dart';
import 'package:dvfoto_app/features/foto_campo/data/field_photo_map_state_store.dart';
import 'package:dvfoto_app/features/foto_campo/data/field_photo_parcel_state_store.dart';
import 'package:dvfoto_app/features/foto_campo/data/field_photo_parcel_remote_state_store.dart';
import 'package:dvfoto_app/features/foto_campo/data/geojson_file_reader.dart';
import 'package:dvfoto_app/features/foto_campo/data/geojson_map_data.dart';
import 'package:dvfoto_app/features/gestion/settings/data/app_settings_store.dart';
import 'package:dvfoto_app/features/gestion/municipalities/domain/municipality.dart';

class FieldPhotoMapPage extends StatefulWidget {
  const FieldPhotoMapPage({
    super.key,
    required this.username,
    required this.municipality,
    this.mapStateStore = const FieldPhotoMapStateStore(),
    this.parcelStateStore = const FieldPhotoParcelStateStore(),
    this.remoteParcelStateStore = const FieldPhotoParcelRemoteStateStore(),
    this.cartographyDownloadStore = const FieldPhotoCartographyDownloadStore(),
    this.cartographyCacheService = const FieldPhotoCartographyCacheService(),
  });

  final String username;
  final Municipality municipality;
  final FieldPhotoMapStateStore mapStateStore;
  final FieldPhotoParcelStateStore parcelStateStore;
  final FieldPhotoParcelRemoteStateStore remoteParcelStateStore;
  final FieldPhotoCartographyDownloadStore cartographyDownloadStore;
  final FieldPhotoCartographyCacheService cartographyCacheService;

  @override
  State<FieldPhotoMapPage> createState() => _FieldPhotoMapPageState();
}

class _FieldPhotoMapPageState extends State<FieldPhotoMapPage>
    with SingleTickerProviderStateMixin {
  static const _selectedParcelStroke = Color(0xFF16A34A);
  static const _selectedParcelFill = Color(0x2E22C55E);
  static const _selectedParcelMarker = Color(0xFF22C55E);
  static const _unselectedParcelStroke = Color(0xFF2563EB);
  static const _unselectedParcelFill = Color(0x2E60A5FA);
  static const _unselectedParcelMarker = Color(0xFF2563EB);
  static const _notViewedParcelStroke = Color(0xFFDC2626);
  static const _notViewedParcelFill = Color(0x59EF4444);
  static const _notViewedParcelMarker = Color(0xFFDC2626);
  static const _markerRing = Color(0xFF111827);
  static const _drawerWidth = 250.0;
  static const _minFocusZoom = 12.0;
  static const _maxFocusZoom = 22.0;

  late final Future<_MapPageData> _mapPageDataFuture;
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  final _mapController = MapController();
  final _imagePicker = ImagePicker();
  final LayerHitNotifier<String> _parcelHitNotifier = ValueNotifier(null);
  final Set<String> _notViewedParcelIds = {};
  final Set<String> _remotePhotoParcelIds = {};
  final Set<String> _downloadedCartographyKeys = {};
  final Map<String, List<LocalFacadePhoto>> _facadePhotosByParcelId = {};
  final Map<String, Map<String, List<String>>> _remotePhotoNamesByParcelId = {};
  late final AnimationController _focusAnimationController;
  VoidCallback? _focusAnimationListener;
  Timer? _saveMapStateTimer;
  Timer? _parcelStateSyncTimer;
  StreamSubscription<List<RemoteParcelViewedState>>?
  _remoteParcelStateSubscription;
  String? _selectedParcelId;
  String? _selectedParcelStateId;
  String? _selectedParcelRefcat;
  bool _isDrawerOpen = false;
  bool _isEndDrawerOpen = false;
  bool _isIcgOrthoVisible = false;
  bool _isCatastroVisible = false;
  bool _areParcelsVisible = true;
  bool _isUploadingDrivePhotos = false;
  int _driveUploadCompleted = 0;
  int _driveUploadTotal = 0;
  _GeoBounds? _municipalityGeoBounds;
  Directory? _cartographyDirectory;
  int? _currentRoundedMapZoom;
  String? _activeCartographyDownloadLayer;
  int _cartographyDownloadCompleted = 0;
  int _cartographyDownloadTotal = 0;
  int _municipalityPhotoCount = 0;
  int _municipalityPhotoStorageBytes = 0;
  int _cartographyStorageBytes = 0;
  bool _isSavingFacadePhoto = false;
  bool _isExportingLocalZip = false;
  File? _lastExportedZipFile;
  double _focusZoom = 18;

  String get _municipalityStateId {
    return widget.municipality.id ?? widget.municipality.name.toLowerCase();
  }

  int get _parcelsWithoutPhotos {
    final parcelsWithPhotos = <String>{
      ..._remotePhotoParcelIds,
      ..._facadePhotosByParcelId.entries
          .where((entry) => entry.value.isNotEmpty)
          .map((entry) => entry.key),
    }.length;

    return (widget.municipality.parcelCount - parcelsWithPhotos).clamp(
      0,
      widget.municipality.parcelCount,
    );
  }

  List<LocalFacadePhoto> get _localFacadePhotos {
    return _facadePhotosByParcelId.values
        .expand((items) => items)
        .toList(growable: false);
  }

  int get _uploadedDrivePhotoCount {
    return _localFacadePhotos.where((photo) => photo.isUploadedToDrive).length;
  }

  List<LocalFacadePhoto> get _pendingDriveUploadPhotos {
    return _localFacadePhotos
        .where((photo) => !photo.isUploadedToDrive)
        .toList(growable: false);
  }

  @override
  void initState() {
    super.initState();
    _mapPageDataFuture = _loadPageData();
    _focusAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
  }

  @override
  void dispose() {
    _saveMapStateTimer?.cancel();
    _parcelStateSyncTimer?.cancel();
    _remoteParcelStateSubscription?.cancel();
    final focusAnimationListener = _focusAnimationListener;
    if (focusAnimationListener != null) {
      _focusAnimationController.removeListener(focusAnimationListener);
    }
    _focusAnimationController.dispose();
    _parcelHitNotifier.dispose();
    _mapController.dispose();
    super.dispose();
  }

  Future<_MapPageData> _loadPageData() async {
    final mapState = await widget.mapStateStore.loadState(
      username: widget.username,
      municipalityId: _municipalityStateId,
    );
    final settingsStore = AppSettingsStore(username: widget.username);
    final settings = await settingsStore.loadSettings();
    final mapData = await _loadMapData();
    final parcelState = await widget.parcelStateStore.loadState(
      municipalityId: _municipalityStateId,
    );
    final downloadedCartographyKeys = await widget.cartographyDownloadStore
        .loadDownloadedKeys(municipalityId: _municipalityStateId);

    _notViewedParcelIds
      ..clear()
      ..addAll(parcelState.notViewedParcelIds);
    _remotePhotoParcelIds
      ..clear()
      ..addAll(parcelState.remotePhotoParcelIds);
    await _syncPendingParcelViewedStates();
    await _syncPendingParcelPhotoStates();
    _startParcelStateSyncTimer();
    _watchRemoteParcelState();
    _downloadedCartographyKeys
      ..clear()
      ..addAll(downloadedCartographyKeys);
    _facadePhotosByParcelId
      ..clear()
      ..addAll(parcelState.facadePhotosByParcelId);
    _municipalityGeoBounds = mapData == null || !mapData.hasGeometry
        ? null
        : _GeoBounds.fromPoints(mapData.points);
    final documentsDirectory = await getApplicationDocumentsDirectory();
    _cartographyDirectory = Directory(
      path.join(
        documentsDirectory.path,
        'field_photo_cartography',
        _safeFilePart(_municipalityStateId),
      ),
    );
    final localStorageStats = await _calculateLocalStorageStats();
    final cartographyStorageBytes = await calculateCartographyStorageBytes(
      _cartographyDirectory,
    );
    if (mounted) {
      setState(() {
        _municipalityPhotoCount = localStorageStats.photoCount;
        _municipalityPhotoStorageBytes = localStorageStats.storageBytes;
        _cartographyStorageBytes = cartographyStorageBytes;
      });
    }

    return _MapPageData(
      mapData: mapData,
      mapState: mapState,
      isMapRotationEnabled: settings.isMapRotationEnabled,
    );
  }

  Future<GeoJsonMapData?> _loadMapData() async {
    final cachedContent = widget.municipality.geoJsonContent;
    if (cachedContent != null && cachedContent.trim().isNotEmpty) {
      return parseGeoJsonMapData(cachedContent);
    }

    final path = widget.municipality.geoJsonPath;
    if (path == null || path.trim().isEmpty) {
      return null;
    }

    final content = await readGeoJsonFile(path);
    return parseGeoJsonMapData(content);
  }

  void _saveMapState(MapCamera camera) {
    _saveMapStateTimer?.cancel();
    _saveMapStateTimer = Timer(const Duration(milliseconds: 350), () {
      widget.mapStateStore.saveState(
        username: widget.username,
        municipalityId: _municipalityStateId,
        state: FieldPhotoMapState(
          centerLatitude: camera.center.latitude,
          centerLongitude: camera.center.longitude,
          zoom: camera.zoom,
        ),
      );
    });
  }

  void _handleMapPositionChanged(MapCamera camera) {
    _saveMapState(camera);
    final roundedZoom = camera.zoom.round();
    if ((_isIcgOrthoVisible || _isCatastroVisible) &&
        roundedZoom != _currentRoundedMapZoom) {
      setState(() {
        _currentRoundedMapZoom = roundedZoom;
      });
    } else {
      _currentRoundedMapZoom = roundedZoom;
    }
  }

  void _changeFocusZoom(double delta) {
    final nextFocusZoom = (_focusZoom + delta).clamp(
      _minFocusZoom,
      _maxFocusZoom,
    );

    setState(() {
      _focusZoom = nextFocusZoom;
    });
    _animateMapTo(_mapController.camera.center, nextFocusZoom);
  }

  void _toggleParcelSelection(GeoJsonMapData mapData) {
    final hitValues = _parcelHitNotifier.value?.hitValues;
    final parcelId = hitValues == null || hitValues.isEmpty
        ? null
        : hitValues.first;

    final parcel = parcelId == null ? null : _findParcel(mapData, parcelId);

    if (parcel == null) {
      setState(() {
        _selectedParcelId = null;
        _selectedParcelStateId = null;
        _selectedParcelRefcat = null;
      });
      return;
    }

    _toggleParcel(parcel);
  }

  void _toggleParcel(GeoJsonParcelPolygon parcel) {
    final shouldSelect = parcel.id != _selectedParcelId;

    setState(() {
      _selectedParcelId = shouldSelect ? parcel.id : null;
      _selectedParcelStateId = shouldSelect ? _parcelStateId(parcel) : null;
      _selectedParcelRefcat = shouldSelect ? parcel.refcat : null;
    });

    if (shouldSelect) {
      _focusParcel(parcel);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _scaffoldKey.currentState?.openEndDrawer();
        }
      });
    } else {
      _closeEndDrawerIfNeeded();
    }
  }

  void _handleEndDrawerChanged(bool isOpened) {
    _isEndDrawerOpen = isOpened;

    if (!isOpened && _selectedParcelId != null) {
      setState(() {
        _selectedParcelId = null;
        _selectedParcelStateId = null;
        _selectedParcelRefcat = null;
      });
    }
  }

  void _handleDrawerChanged(bool isOpened) {
    setState(() {
      _isDrawerOpen = isOpened;
    });
  }

  void _closeEndDrawerIfNeeded() {
    if (_isEndDrawerOpen) {
      Navigator.of(context).pop();
    }
  }

  void _toggleParcelsVisibility() {
    final shouldShowParcels = !_areParcelsVisible;
    setState(() {
      _areParcelsVisible = shouldShowParcels;
      if (!shouldShowParcels) {
        _selectedParcelId = null;
        _selectedParcelStateId = null;
        _selectedParcelRefcat = null;
      }
    });

    if (!shouldShowParcels) {
      _closeEndDrawerIfNeeded();
    }
  }

  void _toggleSelectedParcelViewedState() {
    unawaited(_saveSelectedParcelViewedState());
  }

  Future<void> _saveSelectedParcelViewedState() async {
    final selectedParcelId = _selectedParcelStateId;
    if (selectedParcelId == null) {
      return;
    }

    final isNotViewed = !_notViewedParcelIds.contains(selectedParcelId);
    setState(() {
      if (isNotViewed) {
        _notViewedParcelIds.add(selectedParcelId);
      } else {
        _notViewedParcelIds.remove(selectedParcelId);
      }
    });
    await widget.parcelStateStore.saveViewedState(
      municipalityId: _municipalityStateId,
      parcelId: selectedParcelId,
      refcat: _selectedParcelRefcat ?? '',
      isNotViewed: isNotViewed,
      updatedBy: widget.username,
    );
    await _syncPendingParcelViewedStates();
  }

  void _watchRemoteParcelState() {
    if (!widget.remoteParcelStateStore.isAvailable ||
        _remoteParcelStateSubscription != null) {
      return;
    }

    _remoteParcelStateSubscription = widget.remoteParcelStateStore
        .watchViewedStates(municipalityId: _municipalityStateId)
        .listen((states) async {
          if (!mounted) {
            return;
          }

          await _syncPendingParcelViewedStates();
          await _syncPendingParcelPhotoStates();

          for (final state in states) {
            await widget.parcelStateStore.saveViewedState(
              municipalityId: _municipalityStateId,
              parcelId: state.parcelId,
              refcat: state.refcat,
              isNotViewed: state.isNotViewed,
              updatedBy: state.updatedBy,
              enqueueSync: false,
              syncStatus: 'synced',
            );
            await widget.parcelStateStore.saveParcelPhotoState(
              municipalityId: _municipalityStateId,
              parcelId: state.parcelId,
              refcat: state.refcat,
              hasRemotePhotos: state.hasPhotos,
              localPhotoCount: _localPhotoCountForCurrentUser(state.parcelId),
              updatedBy: state.updatedBy,
              enqueueSync: false,
              photoSyncStatus: 'synced',
            );
          }

          if (!mounted) {
            return;
          }

          setState(() {
            _notViewedParcelIds
              ..clear()
              ..addAll(
                states
                    .where((state) => state.isNotViewed)
                    .map((state) => state.parcelId),
              );
            _remotePhotoParcelIds
              ..clear()
              ..addAll(
                states
                    .where((state) => state.hasPhotos)
                    .map((state) => state.parcelId),
              );
            _remotePhotoNamesByParcelId
              ..clear()
              ..addEntries(
                states.map((state) {
                  return MapEntry(state.parcelId, {
                    for (final summary in state.photoSummaries)
                      summary.username: summary.photoNames,
                  });
                }),
              );
          });
        });
  }

  void _startParcelStateSyncTimer() {
    if (!widget.remoteParcelStateStore.isAvailable ||
        _parcelStateSyncTimer != null) {
      return;
    }

    _parcelStateSyncTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      unawaited(_syncPendingParcelViewedStates());
      unawaited(_syncPendingParcelPhotoStates());
    });
  }

  Future<void> _syncPendingParcelViewedStates() async {
    if (!widget.remoteParcelStateStore.isAvailable) {
      return;
    }

    final pendingItems = await widget.parcelStateStore
        .loadPendingViewedStateSyncItems(municipalityId: _municipalityStateId);
    for (final item in pendingItems) {
      try {
        await widget.remoteParcelStateStore.saveViewedState(
          municipalityId: item.municipalityId,
          parcelId: item.parcelId,
          refcat: item.refcat,
          isNotViewed: item.isNotViewed,
          updatedBy: item.updatedBy,
        );
        await widget.parcelStateStore.markViewedStateSynced(
          municipalityId: item.municipalityId,
          parcelId: item.parcelId,
        );
        await widget.parcelStateStore.markViewedStateSyncItemSynced(item.id);
      } catch (error) {
        await widget.parcelStateStore.markViewedStateSyncItemFailed(
          item.id,
          error,
        );
      }
    }
  }

  Future<void> _saveParcelPhotoSyncState(String parcelId) async {
    final localPhotoCount = _localPhotoCountForCurrentUser(parcelId);
    final hasPhotos = localPhotoCount > 0;
    final hasAnyUserPhotos =
        hasPhotos || _hasRemotePhotosFromAnotherUser(parcelId);

    if (mounted) {
      setState(() {
        if (hasAnyUserPhotos) {
          _remotePhotoParcelIds.add(parcelId);
        } else {
          _remotePhotoParcelIds.remove(parcelId);
        }
      });
    }

    await widget.parcelStateStore.saveParcelPhotoState(
      municipalityId: _municipalityStateId,
      parcelId: parcelId,
      refcat: _selectedParcelRefcat ?? '',
      hasRemotePhotos: hasAnyUserPhotos,
      localPhotoCount: localPhotoCount,
      updatedBy: widget.username,
    );
    await _syncPendingParcelPhotoStates();
  }

  Future<void> _syncPendingParcelPhotoStates() async {
    if (!widget.remoteParcelStateStore.isAvailable) {
      return;
    }

    final pendingItems = await widget.parcelStateStore
        .loadPendingPhotoStateSyncItems(municipalityId: _municipalityStateId);
    for (final item in pendingItems) {
      try {
        await widget.remoteParcelStateStore.saveParcelPhotoState(
          municipalityId: item.municipalityId,
          parcelId: item.parcelId,
          refcat: item.refcat,
          username: item.updatedBy,
          photoCount: item.localPhotoCount,
          photoNames: _localPhotoNamesForUser(item.parcelId, item.updatedBy),
        );
        await widget.parcelStateStore.markPhotoStateSynced(
          municipalityId: item.municipalityId,
          parcelId: item.parcelId,
        );
        await widget.parcelStateStore.markPhotoStateSyncItemSynced(item.id);
      } catch (error) {
        await widget.parcelStateStore.markPhotoStateSyncItemFailed(
          item.id,
          error,
        );
      }
    }
  }

  int _localPhotoCountForCurrentUser(String parcelId) {
    return _localPhotoNamesForUser(parcelId, widget.username).length;
  }

  bool _hasRemotePhotosFromAnotherUser(String parcelId) {
    final currentUser = widget.username.trim().toLowerCase();
    final remoteGroups = _remotePhotoNamesByParcelId[parcelId] ?? const {};
    return remoteGroups.entries.any((entry) {
      return entry.key.trim().toLowerCase() != currentUser &&
          entry.value.isNotEmpty;
    });
  }

  List<String> _localPhotoNamesForUser(String parcelId, String username) {
    return (_facadePhotosByParcelId[parcelId] ?? const <LocalFacadePhoto>[])
        .where(
          (photo) =>
              photo.createdBy.trim().toLowerCase() ==
              username.trim().toLowerCase(),
        )
        .map((photo) => photo.name)
        .toList(growable: false);
  }

  Future<void> _takeFacadePhoto() async {
    final selectedParcelId = _selectedParcelStateId;
    if (selectedParcelId == null) {
      return;
    }

    final photo = await _imagePicker.pickImage(
      source: ImageSource.camera,
      imageQuality: 82,
      maxWidth: 2048,
    );
    if (photo == null || !mounted) {
      return;
    }

    setState(() {
      _isSavingFacadePhoto = true;
    });

    try {
      final photos = _facadePhotosByParcelId.putIfAbsent(
        selectedParcelId,
        () => <LocalFacadePhoto>[],
      );
      final savedPhoto = await widget.parcelStateStore.saveFacadePhoto(
        municipalityId: _municipalityStateId,
        parcelId: selectedParcelId,
        refcat: _selectedParcelRefcat ?? '',
        name: _buildFacadePhotoName(
          _localPhotoCountForCurrentUser(selectedParcelId),
        ),
        bytes: await photo.readAsBytes(),
        createdBy: widget.username,
      );

      if (!mounted) {
        return;
      }

      setState(() {
        photos.add(savedPhoto);
        _municipalityPhotoCount += 1;
      });
      final savedPhotoBytes = await _photoStorageBytes(savedPhoto);
      if (mounted) {
        setState(() {
          _municipalityPhotoStorageBytes += savedPhotoBytes;
        });
      }
      await _saveParcelPhotoSyncState(selectedParcelId);
    } finally {
      if (mounted) {
        setState(() {
          _isSavingFacadePhoto = false;
        });
      }
    }
  }

  String _buildFacadePhotoName(int photoIndex) {
    final refcat = _selectedParcelRefcat?.trim();
    final baseName = refcat == null || refcat.isEmpty ? 'SIN_REFCAT' : refcat;

    return photoIndex == 0 ? baseName : '${baseName}_FOTO_$photoIndex';
  }

  List<LocalFacadePhoto> _selectedParcelFacadePhotos() {
    final selectedParcelId = _selectedParcelStateId;
    if (selectedParcelId == null) {
      return const [];
    }

    return _facadePhotosByParcelId[selectedParcelId] ?? const [];
  }

  List<_FacadePhotoGroup> _selectedParcelPhotoGroups() {
    final selectedParcelId = _selectedParcelStateId;
    if (selectedParcelId == null) {
      return const [];
    }

    final groups = <String, _FacadePhotoGroup>{};
    for (final entry
        in _remotePhotoNamesByParcelId[selectedParcelId]?.entries ??
            const Iterable<MapEntry<String, List<String>>>.empty()) {
      groups[entry.key] = _FacadePhotoGroup(
        username: entry.key,
        remotePhotoNames: entry.value,
        localPhotos: const [],
      );
    }

    for (final photo in _selectedParcelFacadePhotos()) {
      final group = groups[photo.createdBy];
      groups[photo.createdBy] = _FacadePhotoGroup(
        username: photo.createdBy,
        remotePhotoNames: group?.remotePhotoNames ?? const [],
        localPhotos: [...?group?.localPhotos, photo],
      );
    }

    final result = groups.values.toList(growable: false);
    result.sort((a, b) => a.username.compareTo(b.username));
    return result;
  }

  Future<void> _openFacadePhotoViewer(LocalFacadePhoto photo) async {
    final selectedParcelId = _selectedParcelStateId;
    if (selectedParcelId == null) {
      return;
    }

    final initialPhotos =
        _facadePhotosByParcelId[selectedParcelId] ?? const <LocalFacadePhoto>[];
    final initialIndex = initialPhotos.indexWhere(
      (item) => item.id == photo.id,
    );
    final pageController = PageController(
      initialPage: initialIndex < 0 ? 0 : initialIndex,
    );
    var currentIndex = initialIndex < 0 ? 0 : initialIndex;

    await showDialog<void>(
      context: context,
      barrierColor: Colors.black,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final photos =
                _facadePhotosByParcelId[selectedParcelId] ??
                const <LocalFacadePhoto>[];
            if (photos.isEmpty) {
              return const SizedBox.shrink();
            }

            currentIndex = currentIndex.clamp(0, photos.length - 1);
            final currentPhoto = photos[currentIndex];
            final canMarkPrincipal = currentIndex > 0;

            return Dialog.fullscreen(
              backgroundColor: Colors.black,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: PageView.builder(
                      controller: pageController,
                      itemCount: photos.length,
                      onPageChanged: (index) {
                        setDialogState(() {
                          currentIndex = index;
                        });
                      },
                      itemBuilder: (context, index) {
                        final pagePhoto = photos[index];

                        return LayoutBuilder(
                          builder: (context, constraints) {
                            return InteractiveViewer(
                              minScale: 1,
                              maxScale: 4,
                              child: SizedBox(
                                width: constraints.maxWidth,
                                height: constraints.maxHeight,
                                child: Image.file(
                                  File(pagePhoto.localFilePath),
                                  fit: BoxFit.contain,
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                  Positioned(
                    right: 16,
                    top: 16,
                    child: SafeArea(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 320),
                            child: Text(
                              currentPhoto.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton.filledTonal(
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.arrow_forward),
                            tooltip: 'Salir',
                          ),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: SafeArea(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: const Color(0xDD111827),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            child: LayoutBuilder(
                              builder: (context, constraints) {
                                Widget noteButton() {
                                  return _ViewerActionButton(
                                    icon: Icons.edit_note_outlined,
                                    label: 'Nota campo',
                                    onPressed: () async {
                                      await _openFieldNoteDialog(
                                        context,
                                        currentPhoto,
                                      );
                                      if (context.mounted) {
                                        setDialogState(() {});
                                      }
                                    },
                                  );
                                }

                                Widget principalButton() {
                                  return _ViewerActionButton(
                                    icon: Icons.star_outline,
                                    label: 'Marcar principal',
                                    onPressed: canMarkPrincipal
                                        ? () async {
                                            await _markFacadePhotoAsPrincipal(
                                              currentPhoto,
                                            );
                                            currentIndex = 0;
                                            if (pageController.hasClients) {
                                              await pageController
                                                  .animateToPage(
                                                    0,
                                                    duration: const Duration(
                                                      milliseconds: 220,
                                                    ),
                                                    curve: Curves.easeOutCubic,
                                                  );
                                            }
                                            setDialogState(() {});
                                          }
                                        : null,
                                  );
                                }

                                Widget deleteButton() {
                                  return _ViewerActionButton(
                                    icon: Icons.delete_outline,
                                    label: 'Eliminar foto',
                                    backgroundColor: _notViewedParcelStroke,
                                    foregroundColor: Colors.white,
                                    onPressed: () async {
                                      final shouldDelete =
                                          await _confirmDeleteFacadePhoto(
                                            context,
                                            currentPhoto,
                                          );
                                      if (!shouldDelete) {
                                        return;
                                      }

                                      await _deleteFacadePhoto(currentPhoto);
                                      final updatedPhotos =
                                          _facadePhotosByParcelId[selectedParcelId] ??
                                          const <LocalFacadePhoto>[];
                                      if (updatedPhotos.isEmpty &&
                                          context.mounted) {
                                        Navigator.of(context).pop();
                                        return;
                                      }

                                      currentIndex = currentIndex.clamp(
                                        0,
                                        updatedPhotos.length - 1,
                                      );
                                      setDialogState(() {});
                                    },
                                  );
                                }

                                if (constraints.maxWidth < 560) {
                                  return Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      noteButton(),
                                      const SizedBox(height: 12),
                                      principalButton(),
                                      const SizedBox(height: 12),
                                      deleteButton(),
                                    ],
                                  );
                                }

                                return Row(
                                  children: [
                                    Expanded(child: noteButton()),
                                    const SizedBox(width: 18),
                                    Expanded(child: principalButton()),
                                    const SizedBox(width: 18),
                                    Expanded(child: deleteButton()),
                                  ],
                                );
                              },
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (currentPhoto.fieldNote?.isNotEmpty == true)
                    Positioned(
                      left: 16,
                      top: 16,
                      child: SafeArea(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: const Color(0xCC111827),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 320),
                              child: Text(
                                currentPhoto.fieldNote!,
                                style: const TextStyle(color: Colors.white),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );

    pageController.dispose();
  }

  Future<void> _openFieldNoteDialog(
    BuildContext viewerContext,
    LocalFacadePhoto photo,
  ) async {
    final note = await showDialog<String>(
      context: viewerContext,
      builder: (context) => FieldNoteDialog(initialNote: photo.fieldNote),
    );

    if (note == null || !mounted) {
      return;
    }

    await _saveFacadePhotoNote(photo, note.trim());
  }

  Future<void> _saveFacadePhotoNote(LocalFacadePhoto photo, String note) async {
    final selectedParcelId = _selectedParcelStateId;
    if (selectedParcelId == null) {
      return;
    }

    final photos = _facadePhotosByParcelId[selectedParcelId];
    if (photos == null) {
      return;
    }

    final index = photos.indexWhere((item) => item.id == photo.id);
    if (index == -1) {
      return;
    }

    final updatedPhoto = photos[index].copyWith(fieldNote: note);
    setState(() {
      photos[index] = updatedPhoto;
    });
    await widget.parcelStateStore.updateFacadePhotoNote(
      photoId: photo.id,
      note: note,
    );
  }

  Future<bool> _confirmDeleteFacadePhoto(
    BuildContext viewerContext,
    LocalFacadePhoto photo,
  ) async {
    final shouldDelete = await showDialog<bool>(
      context: viewerContext,
      builder: (context) {
        return AlertDialog(
          title: const Text('Eliminar Foto'),
          content: Text('Se eliminará "${photo.name}".'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: _notViewedParcelStroke,
                foregroundColor: Colors.white,
              ),
              child: const Text('Eliminar'),
            ),
          ],
        );
      },
    );

    return shouldDelete == true;
  }

  Future<void> _deleteFacadePhoto(LocalFacadePhoto photo) async {
    final selectedParcelId = _selectedParcelStateId;
    if (selectedParcelId == null) {
      return;
    }

    final deletedPhotoBytes = await _photoStorageBytes(photo);
    final photos = _facadePhotosByParcelId[selectedParcelId];
    if (photos == null) {
      return;
    }

    await widget.parcelStateStore.deleteFacadePhoto(photo);
    final remaining = photos.where((item) => item.id != photo.id).toList();
    final renamed = _renamedFacadePhotos(remaining);
    setState(() {
      _facadePhotosByParcelId[selectedParcelId] = renamed;
      _municipalityPhotoCount = (_municipalityPhotoCount - 1).clamp(0, 1 << 31);
      _municipalityPhotoStorageBytes =
          (_municipalityPhotoStorageBytes - deletedPhotoBytes).clamp(
            0,
            1 << 62,
          );
    });
    await widget.parcelStateStore.renameFacadePhotos(renamed);
    await _saveParcelPhotoSyncState(selectedParcelId);
  }

  Future<_LocalPhotoStorageStats> _calculateLocalStorageStats() async {
    final photos = _facadePhotosByParcelId.values.expand((items) => items);
    var photoCount = 0;
    var storageBytes = 0;

    for (final photo in photos) {
      photoCount += 1;
      storageBytes += await _photoStorageBytes(photo);
    }

    return _LocalPhotoStorageStats(
      photoCount: photoCount,
      storageBytes: storageBytes,
    );
  }

  Future<int> _photoStorageBytes(LocalFacadePhoto photo) async {
    var totalBytes = 0;
    final filePaths = <String>{
      photo.localFilePath,
      if (photo.thumbnailFilePath != null) photo.thumbnailFilePath!,
    };

    for (final filePath in filePaths) {
      final file = File(filePath);
      if (await file.exists()) {
        totalBytes += await file.length();
      }
    }

    return totalBytes;
  }

  String _formatStorageBytes(int bytes) => formatStorageBytes(bytes);

  int get _cartographyDownloadZoom {
    return _focusZoom.round().clamp(
      _minFocusZoom.toInt(),
      _maxFocusZoom.toInt(),
    );
  }

  Directory? get _cartographyBaseDirectory {
    return _cartographyDirectory;
  }

  bool _isCartographyDownloaded(String layer) {
    return _downloadedCartographyKeys.contains(
      FieldPhotoCartographyDownloadStore.keyFor(
        layer: layer,
        zoom: _cartographyDownloadZoom,
      ),
    );
  }

  bool _isCartographyDownloadedAtZoom(String layer, int zoom) {
    return shouldUseLocalCartographyLayer(
      downloadedKeys: _downloadedCartographyKeys,
      layer: layer,
      zoom: zoom,
      hasCartographyDirectory: _cartographyBaseDirectory != null,
    );
  }

  bool _isCartographyDownloading(String layer) {
    return _activeCartographyDownloadLayer == layer;
  }

  bool get _isAnyCartographyDownloading {
    return _activeCartographyDownloadLayer != null;
  }

  Future<void> _refreshCartographyStorageBytes() async {
    final cartographyStorageBytes = await calculateCartographyStorageBytes(
      _cartographyDirectory,
    );
    if (!mounted) {
      return;
    }

    setState(() {
      _cartographyStorageBytes = cartographyStorageBytes;
    });
  }

  TileProvider? _onlineCartographyTileProvider(String layer) {
    final directory = _cartographyDirectory;
    if (directory == null) {
      return null;
    }

    return NetworkTileProvider(
      cachingProvider: CartographyNavigationCacheProvider(
        baseDirectory: directory,
        namespace: layer.toLowerCase(),
        onChanged: _refreshCartographyStorageBytes,
      ),
    );
  }

  Future<void> _exportLocalZip() async {
    if (_isExportingLocalZip) {
      return;
    }

    final photos = _facadePhotosByParcelId.values
        .expand((items) => items)
        .toList(growable: false);
    if (photos.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No hay fotos para exportar')),
      );
      return;
    }

    setState(() {
      _isExportingLocalZip = true;
    });

    try {
      final settingsStore = AppSettingsStore(username: widget.username);
      final settings = await settingsStore.loadSettings();
      final exportsDirectory = await resolveLocalPhotoExportDirectory(
        settings.localExportDirectoryPath,
      );

      final zipName = buildLocalPhotoExportZipName(
        municipalityName: widget.municipality.name,
        username:
            settings.userDisplayName ?? defaultUserDisplayName(widget.username),
        photoCount: photos.length,
      );
      final zipBytes = await buildLocalPhotosZipBytes(
        photos: photos,
        municipalityName: widget.municipality.name,
      );
      if (shouldUseAndroidPublicStorageExport(exportsDirectory.path)) {
        await saveZipToAndroidPublicDirectory(
          fileName: zipName,
          relativeDirectoryPath: androidPublicRelativePath(
            exportsDirectory.path,
          ),
          bytes: zipBytes,
        );
        final shareFile = File(
          path.join((await getTemporaryDirectory()).path, zipName),
        );
        await shareFile.writeAsBytes(zipBytes, flush: true);
        _lastExportedZipFile = shareFile;
      } else {
        await exportsDirectory.create(recursive: true);
        final zipFile = File(path.join(exportsDirectory.path, zipName));
        await zipFile.writeAsBytes(zipBytes, flush: true);
        _lastExportedZipFile = zipFile;
      }

      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('ZIP exportado: $zipName')));
    } catch (_) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo exportar el ZIP')),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isExportingLocalZip = false;
        });
      }
    }
  }

  Future<void> _uploadPendingPhotosToDrive() async {
    if (_isUploadingDrivePhotos) {
      return;
    }

    final pendingPhotos = _pendingDriveUploadPhotos;
    if (pendingPhotos.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No hay fotos pendientes de subir')),
      );
      return;
    }

    const uploadService = FieldPhotoDriveUploadService();
    if (!uploadService.isConfigured) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Configura PHOTO_UPLOAD_WORKER_URL para subir a Drive'),
        ),
      );
      return;
    }

    setState(() {
      _isUploadingDrivePhotos = true;
      _driveUploadCompleted = 0;
      _driveUploadTotal = pendingPhotos.length;
    });

    var uploaded = 0;
    try {
      for (final photo in pendingPhotos) {
        final result = await uploadService.uploadPhoto(
          photo: photo,
          municipalityId: _municipalityStateId,
          municipalityName: widget.municipality.name,
          refcat: photo.refcat,
        );
        await widget.parcelStateStore.markFacadePhotoUploaded(
          photoId: photo.id,
          driveFileId: result.driveFileId,
          driveName: result.driveName,
          webViewLink: result.webViewLink,
        );

        final photos = _facadePhotosByParcelId[photo.parcelId];
        if (photos != null) {
          final index = photos.indexWhere((item) => item.id == photo.id);
          if (index != -1) {
            photos[index] = photos[index].copyWith(
              driveFileId: result.driveFileId,
              driveName: result.driveName,
              driveWebViewLink: result.webViewLink,
            );
          }
        }

        uploaded += 1;
        if (mounted) {
          setState(() {
            _driveUploadCompleted = uploaded;
          });
        }
      }

      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Fotos subidas a Drive: $uploaded')),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Subidas $uploaded/${pendingPhotos.length}. Error: $error',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isUploadingDrivePhotos = false;
        });
      }
    }
  }

  Future<void> _shareLastExportedZip() async {
    final zipFile = _lastExportedZipFile;
    if (zipFile == null || !await zipFile.exists()) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Primero exporta un ZIP')));
      return;
    }

    try {
      await shareExportedZip(zipFile);
    } catch (_) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo compartir el ZIP')),
      );
    }
  }

  String _cartographyDownloadButtonLabel(String layer) {
    if (_isCartographyDownloading(layer)) {
      return 'Descargando $_cartographyDownloadCompleted/$_cartographyDownloadTotal';
    }

    return 'Descargar $layer';
  }

  String _formatCartographyEstimate({required int averageTileBytes}) {
    final tileCount = _estimatedTileCountForMunicipality(
      _cartographyDownloadZoom,
    );
    if (tileCount == null) {
      return 'No disponible';
    }

    return _formatStorageBytes(tileCount * averageTileBytes);
  }

  int? _estimatedTileCountForMunicipality(int zoom) {
    return _tileRangeForMunicipality(zoom)?.tileCount;
  }

  _TileRange? _tileRangeForMunicipality(int zoom) {
    final bounds = _municipalityGeoBounds;
    if (bounds == null) {
      return null;
    }

    final northWest = _tilePoint(bounds.north, bounds.west, zoom);
    final southEast = _tilePoint(bounds.south, bounds.east, zoom);
    final minX = math.min(northWest.x, southEast.x);
    final maxX = math.max(northWest.x, southEast.x);
    final minY = math.min(northWest.y, southEast.y);
    final maxY = math.max(northWest.y, southEast.y);

    return _TileRange(minX: minX, maxX: maxX, minY: minY, maxY: maxY);
  }

  _TilePoint _tilePoint(double latitude, double longitude, int zoom) {
    final clampedLatitude = latitude.clamp(-85.05112878, 85.05112878);
    final clampedLongitude = longitude.clamp(-180.0, 180.0);
    final latitudeRadians = clampedLatitude * math.pi / 180;
    final scale = 1 << zoom;
    final x = ((clampedLongitude + 180) / 360 * scale).floor().clamp(
      0,
      scale - 1,
    );
    final y =
        ((1 -
                    math.log(
                          math.tan(latitudeRadians) +
                              1 / math.cos(latitudeRadians),
                        ) /
                        math.pi) /
                2 *
                scale)
            .floor()
            .clamp(0, scale - 1);

    return _TilePoint(x: x, y: y);
  }

  Future<void> _downloadCartographyLayer(String layerName) async {
    final zoom = _cartographyDownloadZoom;
    if (_isAnyCartographyDownloading || _isCartographyDownloaded(layerName)) {
      return;
    }

    final tileRange = _tileRangeForMunicipality(zoom);
    if (tileRange == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No hay área de parcelas para descargar')),
      );
      return;
    }

    final restoredFromSharedCache = await _downloadCartographyFromSharedCache(
      layerName: layerName,
      zoom: zoom,
    );
    if (restoredFromSharedCache) {
      await _markCartographyLayerDownloaded(layerName: layerName, zoom: zoom);
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$layerName descargado desde caché compartida')),
      );
      return;
    }

    setState(() {
      _activeCartographyDownloadLayer = layerName;
      _cartographyDownloadCompleted = 0;
      _cartographyDownloadTotal = tileRange.tileCount;
    });

    try {
      final tiles = tileRange.tiles();
      var nextTileIndex = 0;
      final concurrency = layerName == 'ICGC' ? 6 : 4;

      Future<void> worker() async {
        while (true) {
          final tileIndex = nextTileIndex;
          if (tileIndex >= tiles.length) {
            return;
          }
          nextTileIndex += 1;

          final tile = tiles[tileIndex];
          await _downloadCartographyTile(
            layerName: layerName,
            zoom: zoom,
            x: tile.x,
            y: tile.y,
          );

          if (!mounted) {
            return;
          }

          setState(() {
            _cartographyDownloadCompleted += 1;
          });
        }
      }

      await Future.wait([
        for (
          var index = 0;
          index < math.min(concurrency, tiles.length);
          index += 1
        )
          worker(),
      ]);

      await _markCartographyLayerDownloaded(layerName: layerName, zoom: zoom);

      if (!mounted) {
        return;
      }

      unawaited(
        _uploadCartographyToSharedCache(layerName: layerName, zoom: zoom),
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$layerName descargado en zoom $zoom')),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo descargar $layerName')),
      );
    } finally {
      if (mounted) {
        setState(() {
          _activeCartographyDownloadLayer = null;
          _cartographyDownloadCompleted = 0;
          _cartographyDownloadTotal = 0;
        });
      }
    }
  }

  Future<bool> _downloadCartographyFromSharedCache({
    required String layerName,
    required int zoom,
  }) async {
    try {
      final layerDirectory = await _cartographyLayerZoomDirectory(
        layerName: layerName,
        zoom: zoom,
      );
      return widget.cartographyCacheService.downloadLayerCache(
        municipalityId: _municipalityStateId,
        layer: layerName,
        zoom: zoom,
        targetDirectory: layerDirectory,
      );
    } catch (_) {
      return false;
    }
  }

  Future<void> _uploadCartographyToSharedCache({
    required String layerName,
    required int zoom,
  }) async {
    try {
      final layerDirectory = await _cartographyLayerZoomDirectory(
        layerName: layerName,
        zoom: zoom,
      );
      await widget.cartographyCacheService.uploadLayerCache(
        municipalityId: _municipalityStateId,
        layer: layerName,
        zoom: zoom,
        sourceDirectory: layerDirectory,
      );
    } catch (_) {
      // Shared cache upload is best-effort; the local offline download is done.
    }
  }

  Future<void> _markCartographyLayerDownloaded({
    required String layerName,
    required int zoom,
  }) async {
    await widget.cartographyDownloadStore.saveDownloaded(
      municipalityId: _municipalityStateId,
      layer: layerName,
      zoom: zoom,
    );

    if (!mounted) {
      return;
    }

    setState(() {
      _downloadedCartographyKeys.add(
        FieldPhotoCartographyDownloadStore.keyFor(layer: layerName, zoom: zoom),
      );
    });
    final cartographyStorageBytes = await calculateCartographyStorageBytes(
      _cartographyDirectory,
    );
    if (!mounted) {
      return;
    }

    setState(() {
      _cartographyStorageBytes = cartographyStorageBytes;
    });
  }

  Future<Directory> _ensureCartographyBaseDirectory() async {
    var cartographyDirectory = _cartographyDirectory;
    if (cartographyDirectory == null) {
      final directory = await getApplicationDocumentsDirectory();
      cartographyDirectory = Directory(
        path.join(
          directory.path,
          'field_photo_cartography',
          _safeFilePart(_municipalityStateId),
        ),
      );
      _cartographyDirectory = cartographyDirectory;
    }

    return cartographyDirectory;
  }

  Future<Directory> _cartographyLayerZoomDirectory({
    required String layerName,
    required int zoom,
  }) async {
    final cartographyDirectory = await _ensureCartographyBaseDirectory();
    return Directory(
      path.join(
        cartographyDirectory.path,
        layerName.toLowerCase(),
        zoom.toString(),
      ),
    );
  }

  Future<void> _downloadCartographyTile({
    required String layerName,
    required int zoom,
    required int x,
    required int y,
  }) async {
    final layerDirectory = await _cartographyLayerZoomDirectory(
      layerName: layerName,
      zoom: zoom,
    );
    final extension = layerName == 'ICGC' ? 'jpg' : 'png';
    final file = File(
      path.join(layerDirectory.path, x.toString(), '$y.$extension'),
    );

    if (await file.exists() && await file.length() > 0) {
      return;
    }

    final url = layerName == 'ICGC'
        ? _icgcTileUrl(zoom: zoom, x: x, y: y)
        : _catastroTileUrl(zoom: zoom, x: x, y: y);
    final client = HttpClient();
    try {
      final request = await client
          .getUrl(Uri.parse(url))
          .timeout(const Duration(seconds: 12));
      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('HTTP ${response.statusCode}', uri: Uri.parse(url));
      }

      final contentType = response.headers.contentType;
      if (contentType == null || contentType.primaryType != 'image') {
        throw const FormatException('La respuesta no es una imagen');
      }

      final bytes = await _readResponseBytes(response);
      if (bytes.lengthInBytes == 0) {
        throw const FormatException('Tile vacía');
      }

      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes, flush: true);
    } finally {
      client.close(force: true);
    }
  }

  Future<Uint8List> _readResponseBytes(HttpClientResponse response) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response) {
      builder.add(chunk);
    }

    return builder.takeBytes();
  }

  String _icgcTileUrl({required int zoom, required int x, required int y}) {
    final bbox = _epsg3857TileBbox(zoom: zoom, x: x, y: y);
    return 'https://geoserveis.icgc.cat/icc_mapesmultibase/noutm/wms/service'
        '?service=WMS'
        '&request=GetMap'
        '&layers=orto'
        '&styles='
        '&format=image%2Fjpeg'
        '&transparent=false'
        '&version=1.1.1'
        '&width=256'
        '&height=256'
        '&srs=EPSG%3A3857'
        '&bbox=${bbox.join(',')}';
  }

  String _catastroTileUrl({required int zoom, required int x, required int y}) {
    final bbox = _epsg3857TileBbox(zoom: zoom, x: x, y: y);
    return 'https://ovc.catastro.meh.es/Cartografia/WMS/ServidorWMS.aspx'
        '?service=WMS'
        '&request=GetMap'
        '&layers=catastro'
        '&styles='
        '&format=image%2Fpng'
        '&transparent=true'
        '&version=1.1.1'
        '&width=256'
        '&height=256'
        '&srs=EPSG%3A3857'
        '&bbox=${bbox.join(',')}';
  }

  List<double> _epsg3857TileBbox({
    required int zoom,
    required int x,
    required int y,
  }) {
    const originShift = 20037508.342789244;
    final scale = 1 << zoom;
    final tileSize = (originShift * 2) / scale;
    final minX = -originShift + x * tileSize;
    final maxX = -originShift + (x + 1) * tileSize;
    final maxY = originShift - y * tileSize;
    final minY = originShift - (y + 1) * tileSize;

    return [minX, minY, maxX, maxY];
  }

  String _safeFilePart(String value) {
    return value.trim().replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');
  }

  Future<void> _markFacadePhotoAsPrincipal(LocalFacadePhoto photo) async {
    final selectedParcelId = _selectedParcelStateId;
    if (selectedParcelId == null) {
      return;
    }

    final photos = _facadePhotosByParcelId[selectedParcelId];
    if (photos == null || photos.isEmpty) {
      return;
    }

    final selectedIndex = photos.indexWhere((item) => item.id == photo.id);
    if (selectedIndex <= 0) {
      return;
    }

    final reordered = <LocalFacadePhoto>[
      photos[selectedIndex],
      ...photos.where((item) => item.id != photo.id),
    ];
    final renamed = _renamedFacadePhotos(reordered);

    setState(() {
      _facadePhotosByParcelId[selectedParcelId] = renamed;
    });
    await widget.parcelStateStore.renameFacadePhotos(renamed);
  }

  List<LocalFacadePhoto> _renamedFacadePhotos(List<LocalFacadePhoto> photos) {
    return [
      for (var index = 0; index < photos.length; index += 1)
        photos[index].copyWith(name: _buildFacadePhotoName(index)),
    ];
  }

  String _parcelStateId(GeoJsonParcelPolygon parcel) {
    final refcat = parcel.refcat.trim();
    return refcat.isEmpty ? parcel.id : refcat;
  }

  GeoJsonParcelPolygon? _findParcel(GeoJsonMapData mapData, String parcelId) {
    for (final parcel in mapData.polygons) {
      if (parcel.id == parcelId) {
        return parcel;
      }
    }

    return null;
  }

  void _focusParcel(GeoJsonParcelPolygon parcel) {
    _animateMapTo(
      LatLngBounds.fromPoints(parcel.points).center,
      _focusZoom,
      offset: const Offset(-_drawerWidth / 2, 0),
    );
  }

  void _returnToFieldPhotoMenu(BuildContext context) {
    final navigator = Navigator.of(context);
    navigator.pop();
    navigator.maybePop();
  }

  void _animateMapTo(
    LatLng targetCenter,
    double targetZoom, {
    Offset offset = Offset.zero,
  }) {
    final currentListener = _focusAnimationListener;
    if (currentListener != null) {
      _focusAnimationController.removeListener(currentListener);
    }

    final startCenter = _mapController.camera.center;
    final startZoom = _mapController.camera.zoom;

    void updateCamera() {
      final value = Curves.easeOutCubic.transform(
        _focusAnimationController.value,
      );
      final latitude = ui.lerpDouble(
        startCenter.latitude,
        targetCenter.latitude,
        value,
      )!;
      final longitude = ui.lerpDouble(
        startCenter.longitude,
        targetCenter.longitude,
        value,
      )!;
      final zoom = ui.lerpDouble(startZoom, targetZoom, value)!;

      _mapController.move(LatLng(latitude, longitude), zoom, offset: offset);
    }

    _focusAnimationController
      ..stop()
      ..reset();
    _focusAnimationListener = updateCamera;
    _focusAnimationController.addListener(updateCamera);
    _focusAnimationController.forward().whenComplete(() {
      _focusAnimationController.removeListener(updateCamera);
      if (_focusAnimationListener == updateCamera) {
        _focusAnimationListener = null;
      }
    });
  }

  List<Polygon<String>> _buildParcelPolygons(GeoJsonMapData mapData) {
    return mapData.polygons
        .map((parcel) {
          final isSelected = parcel.id == _selectedParcelId;
          final isNotViewed = _notViewedParcelIds.contains(
            _parcelStateId(parcel),
          );

          return Polygon<String>(
            points: parcel.points,
            holePointsList: parcel.holePointsList,
            color: isNotViewed
                ? _notViewedParcelFill
                : isSelected
                ? _selectedParcelFill
                : _unselectedParcelFill,
            borderColor: isNotViewed
                ? _notViewedParcelStroke
                : isSelected
                ? _selectedParcelStroke
                : _unselectedParcelStroke,
            borderStrokeWidth: isSelected ? 3 : 2,
            hitValue: parcel.id,
          );
        })
        .toList(growable: false);
  }

  List<Marker> _buildParcelMarkers(GeoJsonMapData mapData) {
    return mapData.polygons
        .map((parcel) {
          final isSelected = parcel.id == _selectedParcelId;
          final isNotViewed = _notViewedParcelIds.contains(
            _parcelStateId(parcel),
          );

          return Marker(
            point: LatLngBounds.fromPoints(parcel.points).center,
            width: 40,
            height: 40,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _toggleParcel(parcel),
              child: Center(
                child: _ParcelMarker(
                  isSelected: isSelected,
                  isNotViewed: isNotViewed,
                ),
              ),
            ),
          );
        })
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: _scaffoldKey,
      drawerScrimColor: Colors.transparent,
      endDrawerEnableOpenDragGesture: false,
      onDrawerChanged: _handleDrawerChanged,
      onEndDrawerChanged: _handleEndDrawerChanged,
      appBar: AppBar(
        title: Text(widget.municipality.name),
        actions: const [SizedBox.shrink()],
      ),
      drawer: Drawer(
        width: _drawerWidth,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.zero,
                    children: [
                      Text(
                        'Total parcelas: ${widget.municipality.parcelCount}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Parcelas sin foto: $_parcelsWithoutPhotos',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 18),
                      _DrawerControlButton(
                        icon: _isIcgOrthoVisible
                            ? Icons.map_outlined
                            : Icons.satellite_alt_outlined,
                        label: _isIcgOrthoVisible
                            ? 'Ver mapa OSM'
                            : 'Ver ortofoto ICGC',
                        onPressed: () {
                          setState(() {
                            _isIcgOrthoVisible = !_isIcgOrthoVisible;
                          });
                        },
                      ),
                      const SizedBox(height: 10),
                      _DrawerControlButton(
                        icon: Icons.layers_outlined,
                        label: _isCatastroVisible
                            ? 'Ocultar Catastro'
                            : 'Mostrar Catastro',
                        onPressed: () {
                          setState(() {
                            _isCatastroVisible = !_isCatastroVisible;
                          });
                        },
                      ),
                      const SizedBox(height: 10),
                      _DrawerControlButton(
                        icon: _areParcelsVisible
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        label: _areParcelsVisible
                            ? 'Ocultar parcelas'
                            : 'Mostrar parcelas',
                        onPressed: _toggleParcelsVisibility,
                      ),
                      const SizedBox(height: 10),
                      const _DrawerControlButton(
                        icon: Icons.sticky_note_2_outlined,
                        label: 'Notas parcelas',
                        onPressed: null,
                      ),
                      const SizedBox(height: 20),
                      const Divider(height: 1),
                      const SizedBox(height: 20),
                      Text(
                        'Zoom mínimo enfoque',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          IconButton.outlined(
                            tooltip: 'Reducir zoom de enfoque',
                            onPressed: _focusZoom <= _minFocusZoom
                                ? null
                                : () => _changeFocusZoom(-1),
                            icon: const Icon(Icons.remove),
                          ),
                          Expanded(
                            child: Text(
                              _focusZoom.toStringAsFixed(0),
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.headlineSmall
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                          ),
                          IconButton.outlined(
                            tooltip: 'Aumentar zoom de enfoque',
                            onPressed: _focusZoom >= _maxFocusZoom
                                ? null
                                : () => _changeFocusZoom(1),
                            icon: const Icon(Icons.add),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      const Divider(height: 1),
                      const SizedBox(height: 20),
                      Text(
                        'Almacenamiento local',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 12),
                      _DrawerInfoRow(
                        label: 'Fotos guardadas',
                        value: _pendingDriveUploadPhotos.length.toString(),
                      ),
                      const SizedBox(height: 8),
                      _DrawerInfoRow(
                        label: 'Espacio usado',
                        value: _formatStorageBytes(
                          _municipalityPhotoStorageBytes,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'Descargar cartografia',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 12),
                      _DrawerControlButton(
                        icon: Icons.satellite_alt_outlined,
                        label: _cartographyDownloadButtonLabel('ICGC'),
                        onPressed:
                            _isCartographyDownloaded('ICGC') ||
                                _isAnyCartographyDownloading
                            ? null
                            : () => _downloadCartographyLayer('ICGC'),
                      ),
                      const SizedBox(height: 10),
                      _DrawerControlButton(
                        icon: Icons.layers_outlined,
                        label: _cartographyDownloadButtonLabel('Catastro'),
                        onPressed:
                            _isCartographyDownloaded('Catastro') ||
                                _isAnyCartographyDownloading
                            ? null
                            : () => _downloadCartographyLayer('Catastro'),
                      ),
                      const SizedBox(height: 12),
                      _isCartographyDownloaded('ICGC')
                          ? _CartographyDownloadedStatus(
                              label: 'Capa ICGC',
                              zoom: _cartographyDownloadZoom,
                            )
                          : _CartographyEstimateText(
                              text:
                                  'Capa ICGC (zoom $_cartographyDownloadZoom): '
                                  '${_formatCartographyEstimate(averageTileBytes: 45000)} aprox',
                            ),
                      const SizedBox(height: 8),
                      _isCartographyDownloaded('Catastro')
                          ? _CartographyDownloadedStatus(
                              label: 'Capa Catastro',
                              zoom: _cartographyDownloadZoom,
                            )
                          : _CartographyEstimateText(
                              text:
                                  'Capa Catastro (zoom $_cartographyDownloadZoom): '
                                  '${_formatCartographyEstimate(averageTileBytes: 25000)} aprox',
                            ),
                      const SizedBox(height: 8),
                      _DrawerInfoRow(
                        label: 'Espacio usado',
                        value: _formatStorageBytes(_cartographyStorageBytes),
                      ),
                      const SizedBox(height: 20),
                      const Divider(height: 1),
                      const SizedBox(height: 20),
                      Text(
                        'Almacenamiento servidor',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 12),
                      _DrawerInfoRow(
                        label: 'Pendientes de subir',
                        value: _pendingDriveUploadPhotos.length.toString(),
                      ),
                      const SizedBox(height: 8),
                      _DrawerInfoRow(
                        label: 'Fotos subidas',
                        value: _uploadedDrivePhotoCount.toString(),
                      ),
                      const SizedBox(height: 8),
                      _DrawerControlButton(
                        icon: Icons.cloud_upload_outlined,
                        label: _isUploadingDrivePhotos
                            ? 'Subiendo $_driveUploadCompleted/$_driveUploadTotal'
                            : 'Sincronizar Drive',
                        onPressed:
                            _isUploadingDrivePhotos ||
                                _pendingDriveUploadPhotos.isEmpty
                            ? null
                            : _uploadPendingPhotosToDrive,
                      ),
                      const SizedBox(height: 20),
                      const Divider(height: 1),
                      const SizedBox(height: 20),
                      Text(
                        'Exportar local',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 12),
                      _DrawerControlButton(
                        icon: Icons.archive_outlined,
                        label: _isExportingLocalZip
                            ? 'Exportando ZIP'
                            : 'Exportar ZIP',
                        onPressed: _isExportingLocalZip
                            ? null
                            : _exportLocalZip,
                      ),
                      const SizedBox(height: 10),
                      _DrawerControlButton(
                        icon: Icons.ios_share_outlined,
                        label: 'Compartir ZIP',
                        onPressed: _lastExportedZipFile == null
                            ? null
                            : _shareLastExportedZip,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => _returnToFieldPhotoMenu(context),
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Volver'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      endDrawer: Drawer(
        width: _drawerWidth,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                RichText(
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  text: TextSpan(
                    style: Theme.of(context).textTheme.bodyMedium,
                    children: [
                      const TextSpan(
                        text: 'REFCAT: ',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      TextSpan(
                        text: _selectedParcelRefcat?.isNotEmpty == true
                            ? _selectedParcelRefcat
                            : '-',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _selectedParcelId == null
                      ? null
                      : _toggleSelectedParcelViewedState,
                  style: FilledButton.styleFrom(
                    backgroundColor:
                        _notViewedParcelIds.contains(_selectedParcelStateId)
                        ? _notViewedParcelStroke
                        : _unselectedParcelStroke,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(44),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: Text(
                    _notViewedParcelIds.contains(_selectedParcelStateId)
                        ? 'Marcar no vista'
                        : 'Marcar vista',
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _selectedParcelId == null
                      ? null
                      : _takeFacadePhoto,
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: const Text('Foto fachada'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(44),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  'Fotos',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: _selectedParcelPhotoGroups().isEmpty
                      ? FacadePhotoListPlaceholder(
                          isSaving: _isSavingFacadePhoto,
                        )
                      : ListView(
                          padding: EdgeInsets.zero,
                          children: [
                            for (final group in _selectedParcelPhotoGroups())
                              Padding(
                                padding: const EdgeInsets.only(bottom: 16),
                                child: _FacadePhotoGroupView(
                                  group: group,
                                  onLocalPhotoTap: _openFacadePhotoViewer,
                                ),
                              ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
      body: FutureBuilder<_MapPageData>(
        future: _mapPageDataFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }

          final pageData = snapshot.data;
          final savedMapState = pageData?.mapState;
          final savedCenter = savedMapState == null
              ? null
              : LatLng(
                  savedMapState.centerLatitude,
                  savedMapState.centerLongitude,
                );
          final savedZoom = savedMapState?.zoom;
          final loadedMapData = pageData?.mapData;
          final isMapRotationEnabled = pageData?.isMapRotationEnabled ?? false;
          final roundedMapZoom =
              _currentRoundedMapZoom ?? (savedZoom ?? 15).round();
          final mapData = loadedMapData?.hasGeometry == true
              ? loadedMapData
              : null;
          final hasGeometry = mapData != null;
          final hasSavedState = savedCenter != null && savedZoom != null;

          return Stack(
            children: [
              FlutterMap(
                mapController: _mapController,
                options: MapOptions(
                  initialCenter: hasSavedState
                      ? savedCenter
                      : hasGeometry
                      ? mapData.points.first
                      : const LatLng(40.4168, -3.7038),
                  initialZoom: hasSavedState
                      ? savedZoom
                      : hasGeometry
                      ? 15
                      : 6,
                  initialCameraFit:
                      !hasSavedState && hasGeometry && mapData.points.length > 1
                      ? CameraFit.coordinates(
                          coordinates: mapData.points,
                          padding: const EdgeInsets.all(48),
                          maxZoom: 17,
                        )
                      : null,
                  interactionOptions: InteractionOptions(
                    flags: isMapRotationEnabled
                        ? InteractiveFlag.all
                        : InteractiveFlag.all & ~InteractiveFlag.rotate,
                  ),
                  onPositionChanged: (camera, _) =>
                      _handleMapPositionChanged(camera),
                  onTap: (_, _) {
                    if (mapData == null) {
                      setState(() {
                        _selectedParcelId = null;
                        _selectedParcelStateId = null;
                        _selectedParcelRefcat = null;
                      });
                      return;
                    }

                    _toggleParcelSelection(mapData);
                  },
                ),
                children: [
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.example.dvfoto_app',
                  ),
                  if (_isIcgOrthoVisible)
                    _isCartographyDownloadedAtZoom('ICGC', roundedMapZoom) &&
                            _cartographyBaseDirectory != null
                        ? TileLayer(
                            urlTemplate: 'local://icgc/{z}/{x}/{y}.jpg',
                            tileProvider: _LocalCartographyTileProvider(
                              baseDirectory: _cartographyBaseDirectory!,
                              layer: 'ICGC',
                              extension: 'jpg',
                            ),
                            maxNativeZoom: roundedMapZoom,
                            userAgentPackageName: 'com.example.dvfoto_app',
                          )
                        : TileLayer(
                            wmsOptions: WMSTileLayerOptions(
                              baseUrl:
                                  'https://geoserveis.icgc.cat/icc_mapesmultibase/noutm/wms/service?',
                              layers: const ['orto'],
                              format: 'image/jpeg',
                              transparent: false,
                              version: '1.1.1',
                              crs: const Epsg3857(),
                            ),
                            tileProvider: _onlineCartographyTileProvider(
                              'ICGC',
                            ),
                            userAgentPackageName: 'com.example.dvfoto_app',
                          ),
                  if (_isCatastroVisible)
                    _isCartographyDownloadedAtZoom(
                              'Catastro',
                              roundedMapZoom,
                            ) &&
                            _cartographyBaseDirectory != null
                        ? Opacity(
                            opacity: 0.82,
                            child: TileLayer(
                              urlTemplate: 'local://catastro/{z}/{x}/{y}.png',
                              tileProvider: _LocalCartographyTileProvider(
                                baseDirectory: _cartographyBaseDirectory!,
                                layer: 'Catastro',
                                extension: 'png',
                              ),
                              maxNativeZoom: roundedMapZoom,
                              userAgentPackageName: 'com.example.dvfoto_app',
                            ),
                          )
                        : Opacity(
                            opacity: 0.82,
                            child: buildOnlineCatastroTileLayer(
                              tileProvider: _onlineCartographyTileProvider(
                                'Catastro',
                              ),
                            ),
                          ),
                  if (_areParcelsVisible &&
                      hasGeometry &&
                      mapData.polygons.isNotEmpty)
                    PolygonLayer<String>(
                      polygons: _buildParcelPolygons(mapData),
                      hitNotifier: _parcelHitNotifier,
                    ),
                  if (hasGeometry && mapData.polylines.isNotEmpty)
                    PolylineLayer(polylines: mapData.polylines),
                  if (hasGeometry && mapData.markers.isNotEmpty)
                    MarkerLayer(markers: mapData.markers),
                  if (_areParcelsVisible &&
                      hasGeometry &&
                      mapData.polygons.isNotEmpty)
                    MarkerLayer(markers: _buildParcelMarkers(mapData)),
                ],
              ),
              if (snapshot.hasError || !hasGeometry)
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 16,
                  child: _MapStatusBanner(
                    message: snapshot.hasError
                        ? 'No se pudo cargar el GeoJSON'
                        : 'Mapa base sin geometrias del municipio',
                  ),
                ),
              if (_isDrawerOpen)
                const Positioned.fill(
                  child: IgnorePointer(
                    child: ColoredBox(color: Color(0x66000000)),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

TileLayer buildOnlineCatastroTileLayer({TileProvider? tileProvider}) {
  return TileLayer(
    wmsOptions: WMSTileLayerOptions(
      baseUrl: 'https://ovc.catastro.meh.es/Cartografia/WMS/ServidorWMS.aspx?',
      layers: const ['catastro'],
      format: 'image/png',
      transparent: true,
      version: '1.1.1',
      crs: const Epsg3857(),
    ),
    tileProvider: tileProvider,
    userAgentPackageName: 'com.example.dvfoto_app',
  );
}

String formatStorageBytes(int bytes) {
  if (bytes <= 0) {
    return '0 MB';
  }

  const units = ['B', 'KB', 'MB', 'GB'];
  var value = bytes.toDouble();
  var unitIndex = 0;
  while (value >= 1024 && unitIndex < units.length - 1) {
    value /= 1024;
    unitIndex += 1;
  }

  return unitIndex == 0
      ? '${value.toStringAsFixed(0)} ${units[unitIndex]}'
      : '${value.toStringAsFixed(1)} ${units[unitIndex]}';
}

bool shouldUseLocalCartographyLayer({
  required Set<String> downloadedKeys,
  required String layer,
  required int zoom,
  required bool hasCartographyDirectory,
}) {
  return hasCartographyDirectory &&
      downloadedKeys.contains(
        FieldPhotoCartographyDownloadStore.keyFor(layer: layer, zoom: zoom),
      );
}

class CartographyNavigationCacheProvider implements MapCachingProvider {
  const CartographyNavigationCacheProvider({
    required this.baseDirectory,
    required this.namespace,
    this.onChanged,
  });

  final Directory baseDirectory;
  final String namespace;
  final Future<void> Function()? onChanged;

  Directory get _cacheDirectory {
    return Directory(
      path.join(baseDirectory.path, 'navigation_cache', namespace),
    );
  }

  @override
  bool get isSupported => true;

  @override
  Future<CachedMapTile?> getTile(String url) async {
    final bytesFile = _bytesFile(url);
    final metadataFile = _metadataFile(url);
    if (!await bytesFile.exists() || !await metadataFile.exists()) {
      return null;
    }

    final metadata = await _readMetadata(metadataFile);
    if (metadata == null) {
      return null;
    }

    return (bytes: await bytesFile.readAsBytes(), metadata: metadata);
  }

  @override
  Future<void> putTile({
    required String url,
    required CachedMapTileMetadata metadata,
    Uint8List? bytes,
  }) async {
    final bytesFile = _bytesFile(url);
    final metadataFile = _metadataFile(url);
    await bytesFile.parent.create(recursive: true);

    if (bytes != null) {
      await bytesFile.writeAsBytes(bytes, flush: true);
    }
    if (!await bytesFile.exists()) {
      return;
    }

    await metadataFile.writeAsString(_encodeMetadata(metadata), flush: true);
    final onChanged = this.onChanged;
    if (onChanged != null) {
      unawaited(onChanged());
    }
  }

  File _bytesFile(String url) {
    return File(path.join(_cacheDirectory.path, '${_cacheKey(url)}.tile'));
  }

  File _metadataFile(String url) {
    return File(path.join(_cacheDirectory.path, '${_cacheKey(url)}.json'));
  }

  String _cacheKey(String url) {
    var hash = 0x811c9dc5;
    for (final unit in utf8.encode(url)) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }

    return hash.toRadixString(16).padLeft(8, '0');
  }

  String _encodeMetadata(CachedMapTileMetadata metadata) {
    return jsonEncode({
      'staleAt': metadata.staleAt.toIso8601String(),
      'lastModified': metadata.lastModified?.toIso8601String(),
      'etag': metadata.etag,
    });
  }

  Future<CachedMapTileMetadata?> _readMetadata(File file) async {
    try {
      final data = jsonDecode(await file.readAsString());
      if (data is! Map<String, Object?>) {
        return null;
      }

      final staleAt = data['staleAt'];
      if (staleAt is! String) {
        return null;
      }

      final lastModified = data['lastModified'];
      return CachedMapTileMetadata(
        staleAt: DateTime.parse(staleAt),
        lastModified: lastModified is String
            ? DateTime.parse(lastModified)
            : null,
        etag: data['etag'] as String?,
      );
    } catch (_) {
      return null;
    }
  }
}

Future<int> calculateCartographyStorageBytes(Directory? directory) async {
  if (directory == null || !await directory.exists()) {
    return 0;
  }

  var totalBytes = 0;
  await for (final entity in directory.list(
    recursive: true,
    followLinks: false,
  )) {
    if (entity is File) {
      totalBytes += await entity.length();
    }
  }

  return totalBytes;
}

String buildLocalPhotoExportZipName({
  required String municipalityName,
  required String username,
  required int photoCount,
}) {
  final municipality = sanitizeExportFilePart(municipalityName);
  final user = sanitizeExportFilePart(username.split('@').first);
  return 'fotos-$municipality-$user-$photoCount.zip';
}

String buildFieldNotesCsvName(int noteCount) {
  return 'nota_campo-$noteCount.csv';
}

String sanitizeExportFilePart(String value) {
  final sanitized = value
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'_+'), '_')
      .replaceAll(RegExp(r'^_|_$'), '');
  return sanitized.isEmpty ? 'sin_nombre' : sanitized;
}

String buildFieldNotesCsv(Iterable<LocalFacadePhoto> photos) {
  final buffer = StringBuffer('refcat,nota\n');
  for (final photo in photos) {
    final note = photo.fieldNote?.trim();
    if (note == null || note.isEmpty) {
      continue;
    }

    buffer.writeln('${csvCell(photo.parcelId)},${csvCell(note)}');
  }

  return buffer.toString();
}

String csvCell(String value) {
  final escaped = value.replaceAll('"', '""');
  return '"$escaped"';
}

int countFieldNotes(Iterable<LocalFacadePhoto> photos) {
  return photos
      .where((photo) => photo.fieldNote?.trim().isNotEmpty == true)
      .length;
}

Future<void> exportLocalPhotosZip({
  required File outputFile,
  required List<LocalFacadePhoto> photos,
  required String municipalityName,
}) async {
  await outputFile.parent.create(recursive: true);
  await outputFile.writeAsBytes(
    await buildLocalPhotosZipBytes(
      photos: photos,
      municipalityName: municipalityName,
    ),
    flush: true,
  );
}

Future<Uint8List> buildLocalPhotosZipBytes({
  required List<LocalFacadePhoto> photos,
  required String municipalityName,
}) async {
  final entries = <ZipEntryData>[];
  final municipalityPart = sanitizeExportFilePart(municipalityName);

  for (final photo in photos) {
    final file = File(photo.localFilePath);
    if (!await file.exists()) {
      continue;
    }

    final parcelPart = sanitizeExportFilePart(photo.parcelId);
    final photoPart = sanitizeExportFilePart(photo.name);
    final extension = path.extension(photo.localFilePath).toLowerCase();
    final fileName = extension.isEmpty ? photoPart : '$photoPart$extension';
    entries.add(
      ZipEntryData(
        path: 'fotos/$municipalityPart/$parcelPart/$fileName',
        bytes: await file.readAsBytes(),
      ),
    );
  }

  final notesCsv = buildFieldNotesCsv(photos);
  entries.add(
    ZipEntryData(
      path: buildFieldNotesCsvName(countFieldNotes(photos)),
      bytes: Uint8List.fromList(utf8.encode(notesCsv)),
    ),
  );

  return buildStoredZip(entries);
}

Future<Directory> resolveLocalPhotoExportDirectory(
  String? configuredDirectoryPath,
) async {
  final configuredPath = configuredDirectoryPath?.trim();
  if (configuredPath != null && configuredPath.isNotEmpty) {
    return Directory(configuredPath);
  }

  final documentsDirectory = await getApplicationDocumentsDirectory();
  return Directory(path.join(documentsDirectory.path, 'DVFoto'));
}

const MethodChannel _localExportChannel = MethodChannel(
  'com.example.dvfoto_app/local_export',
);

bool shouldUseAndroidPublicStorageExport(String directoryPath) {
  if (!Platform.isAndroid) {
    return false;
  }

  final normalized = directoryPath.replaceAll('\\', '/').toLowerCase();
  return (normalized.startsWith('/storage/emulated/0/') ||
          normalized.startsWith('/sdcard/')) &&
      !normalized.contains('/android/data/');
}

String androidPublicRelativePath(String directoryPath) {
  final normalized = directoryPath.replaceAll('\\', '/');
  final lower = normalized.toLowerCase();
  if (lower.startsWith('/storage/emulated/0/')) {
    return normalized.substring('/storage/emulated/0/'.length);
  }
  if (lower.startsWith('/sdcard/')) {
    return normalized.substring('/sdcard/'.length);
  }

  return normalized.replaceAll(RegExp(r'^/+'), '');
}

Future<void> saveZipToAndroidPublicDirectory({
  required String fileName,
  required String relativeDirectoryPath,
  required Uint8List bytes,
}) {
  return _localExportChannel.invokeMethod<void>('saveZipToPublicDirectory', {
    'fileName': fileName,
    'relativeDirectoryPath': relativeDirectoryPath,
    'bytes': bytes,
  });
}

Future<void> shareExportedZip(File file) {
  return _localExportChannel.invokeMethod<void>('shareZip', {
    'path': file.path,
  });
}

class ZipEntryData {
  const ZipEntryData({required this.path, required this.bytes});

  final String path;
  final Uint8List bytes;
}

Uint8List buildStoredZip(List<ZipEntryData> entries) {
  final output = BytesBuilder(copy: false);
  final centralDirectory = BytesBuilder(copy: false);
  var localHeaderOffset = 0;

  for (final entry in entries) {
    final nameBytes = utf8.encode(entry.path);
    final crc = crc32(entry.bytes);

    _writeUint32(output, 0x04034b50);
    _writeUint16(output, 20);
    _writeUint16(output, 0x0800);
    _writeUint16(output, 0);
    _writeUint16(output, 0);
    _writeUint16(output, 0);
    _writeUint32(output, crc);
    _writeUint32(output, entry.bytes.length);
    _writeUint32(output, entry.bytes.length);
    _writeUint16(output, nameBytes.length);
    _writeUint16(output, 0);
    output.add(nameBytes);
    output.add(entry.bytes);

    _writeUint32(centralDirectory, 0x02014b50);
    _writeUint16(centralDirectory, 20);
    _writeUint16(centralDirectory, 20);
    _writeUint16(centralDirectory, 0x0800);
    _writeUint16(centralDirectory, 0);
    _writeUint16(centralDirectory, 0);
    _writeUint16(centralDirectory, 0);
    _writeUint32(centralDirectory, crc);
    _writeUint32(centralDirectory, entry.bytes.length);
    _writeUint32(centralDirectory, entry.bytes.length);
    _writeUint16(centralDirectory, nameBytes.length);
    _writeUint16(centralDirectory, 0);
    _writeUint16(centralDirectory, 0);
    _writeUint16(centralDirectory, 0);
    _writeUint16(centralDirectory, 0);
    _writeUint32(centralDirectory, 0);
    _writeUint32(centralDirectory, localHeaderOffset);
    centralDirectory.add(nameBytes);

    localHeaderOffset += 30 + nameBytes.length + entry.bytes.length;
  }

  final centralDirectoryBytes = centralDirectory.takeBytes();
  final centralDirectoryOffset = localHeaderOffset;
  output.add(centralDirectoryBytes);

  _writeUint32(output, 0x06054b50);
  _writeUint16(output, 0);
  _writeUint16(output, 0);
  _writeUint16(output, entries.length);
  _writeUint16(output, entries.length);
  _writeUint32(output, centralDirectoryBytes.length);
  _writeUint32(output, centralDirectoryOffset);
  _writeUint16(output, 0);

  return output.takeBytes();
}

int crc32(List<int> bytes) {
  var crc = 0xffffffff;
  for (final byte in bytes) {
    crc ^= byte;
    for (var bit = 0; bit < 8; bit += 1) {
      final mask = -(crc & 1);
      crc = (crc >> 1) ^ (0xedb88320 & mask);
    }
  }

  return (crc ^ 0xffffffff) & 0xffffffff;
}

void _writeUint16(BytesBuilder builder, int value) {
  builder.add([value & 0xff, (value >> 8) & 0xff]);
}

void _writeUint32(BytesBuilder builder, int value) {
  builder.add([
    value & 0xff,
    (value >> 8) & 0xff,
    (value >> 16) & 0xff,
    (value >> 24) & 0xff,
  ]);
}

class _ParcelMarker extends StatelessWidget {
  const _ParcelMarker({required this.isSelected, required this.isNotViewed});

  final bool isSelected;
  final bool isNotViewed;

  @override
  Widget build(BuildContext context) {
    final markerSize = isSelected ? 20.0 : 14.0;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: isSelected
            ? _FieldPhotoMapPageState._selectedParcelMarker
            : isNotViewed
            ? _FieldPhotoMapPageState._notViewedParcelMarker
            : _FieldPhotoMapPageState._unselectedParcelMarker,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 3),
        boxShadow: const [
          BoxShadow(
            color: _FieldPhotoMapPageState._markerRing,
            spreadRadius: 2,
            blurRadius: 0,
          ),
          BoxShadow(
            color: Color(0x8C000000),
            offset: Offset(0, 2),
            blurRadius: 8,
          ),
        ],
      ),
      child: SizedBox(width: markerSize, height: markerSize),
    );
  }
}

class _ViewerActionButton extends StatelessWidget {
  const _ViewerActionButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.backgroundColor,
    this.foregroundColor = Colors.white,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final Color? backgroundColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 24),
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      style: FilledButton.styleFrom(
        backgroundColor:
            backgroundColor ?? _FieldPhotoMapPageState._unselectedParcelStroke,
        foregroundColor: foregroundColor,
        disabledBackgroundColor: const Color(0xFF4B5563),
        disabledForegroundColor: const Color(0xFFE5E7EB),
        minimumSize: const Size.fromHeight(58),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        tapTargetSize: MaterialTapTargetSize.padded,
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }
}

class FieldNoteDialog extends StatefulWidget {
  const FieldNoteDialog({super.key, required this.initialNote});

  final String? initialNote;

  @override
  State<FieldNoteDialog> createState() => _FieldNoteDialogState();
}

class _FieldNoteDialogState extends State<FieldNoteDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialNote ?? '');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final visibleHeight =
        mediaQuery.size.height -
        mediaQuery.viewInsets.bottom -
        mediaQuery.padding.vertical;
    final dialogMaxHeight = math.max(
      180.0,
      math.min(360.0, visibleHeight - 16),
    );

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 520, maxHeight: dialogMaxHeight),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Nota Campo',
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: TextField(
                  controller: _controller,
                  autofocus: true,
                  expands: true,
                  minLines: null,
                  maxLines: null,
                  keyboardType: TextInputType.multiline,
                  textAlignVertical: TextAlignVertical.top,
                  decoration: const InputDecoration(
                    hintText: 'Escribe una nota',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancelar'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () =>
                        Navigator.of(context).pop(_controller.text),
                    child: const Text('Guardar'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FacadePhotoGroup {
  const _FacadePhotoGroup({
    required this.username,
    required this.remotePhotoNames,
    required this.localPhotos,
  });

  final String username;
  final List<String> remotePhotoNames;
  final List<LocalFacadePhoto> localPhotos;
}

class _FacadePhotoGroupView extends StatelessWidget {
  const _FacadePhotoGroupView({
    required this.group,
    required this.onLocalPhotoTap,
  });

  final _FacadePhotoGroup group;
  final ValueChanged<LocalFacadePhoto> onLocalPhotoTap;

  @override
  Widget build(BuildContext context) {
    final localPhotoNames = group.localPhotos
        .map((photo) => photo.name)
        .toSet();
    final remoteOnlyPhotoNames = group.remotePhotoNames
        .where((name) => !localPhotoNames.contains(name))
        .toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Fotos de ${group.username}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        for (final photo in group.localPhotos)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _FacadePhotoTile(
              photo: photo,
              onTap: () => onLocalPhotoTap(photo),
            ),
          ),
        for (final photoName in remoteOnlyPhotoNames)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _RemoteFacadePhotoNameTile(photoName: photoName),
          ),
      ],
    );
  }
}

class _FacadePhotoTile extends StatelessWidget {
  const _FacadePhotoTile({required this.photo, required this.onTap});

  final LocalFacadePhoto photo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final previewPath = photo.thumbnailFilePath ?? photo.localFilePath;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Image.file(
              File(previewPath),
              height: 120,
              width: double.infinity,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) {
                return const SizedBox(
                  height: 120,
                  child: Center(child: Icon(Icons.broken_image_outlined)),
                );
              },
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
              ),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  photo.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RemoteFacadePhotoNameTile extends StatelessWidget {
  const _RemoteFacadePhotoNameTile({required this.photoName});

  final String photoName;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            const Icon(Icons.photo_outlined, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                photoName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class FacadePhotoListPlaceholder extends StatelessWidget {
  const FacadePhotoListPlaceholder({super.key, required this.isSaving});

  final bool isSaving;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        Text(
          isSaving ? 'Guardando foto' : 'No hay fotos',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ],
    );
  }
}

class _DrawerInfoRow extends StatelessWidget {
  const _DrawerInfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return RichText(
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      text: TextSpan(
        style: Theme.of(context).textTheme.bodyMedium,
        children: [
          TextSpan(text: '$label: '),
          TextSpan(
            text: value,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

class _DrawerControlButton extends StatelessWidget {
  const _DrawerControlButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 20),
      label: Align(
        alignment: Alignment.centerLeft,
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      style: OutlinedButton.styleFrom(
        alignment: Alignment.centerLeft,
        minimumSize: const Size.fromHeight(42),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }
}

class _CartographyEstimateText extends StatelessWidget {
  const _CartographyEstimateText({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(
        context,
      ).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700),
    );
  }
}

class _CartographyDownloadedStatus extends StatelessWidget {
  const _CartographyDownloadedStatus({required this.label, required this.zoom});

  final String label;
  final int zoom;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Icon(
          Icons.check_circle,
          color: _FieldPhotoMapPageState._selectedParcelMarker,
          size: 20,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            '$label (zoom $zoom): OK',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: _FieldPhotoMapPageState._selectedParcelStroke,
            ),
          ),
        ),
      ],
    );
  }
}

class _LocalCartographyTileProvider extends TileProvider {
  _LocalCartographyTileProvider({
    required this.baseDirectory,
    required this.layer,
    required this.extension,
  });

  final Directory baseDirectory;
  final String layer;
  final String extension;

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    final file = File(
      path.join(
        baseDirectory.path,
        layer.toLowerCase(),
        coordinates.z.toString(),
        coordinates.x.toString(),
        '${coordinates.y}.$extension',
      ),
    );

    return FileImage(file);
  }
}

class _MapPageData {
  const _MapPageData({
    required this.mapData,
    required this.mapState,
    required this.isMapRotationEnabled,
  });

  final GeoJsonMapData? mapData;
  final FieldPhotoMapState? mapState;
  final bool isMapRotationEnabled;
}

class _GeoBounds {
  const _GeoBounds({
    required this.north,
    required this.south,
    required this.east,
    required this.west,
  });

  factory _GeoBounds.fromPoints(List<LatLng> points) {
    var north = points.first.latitude;
    var south = points.first.latitude;
    var east = points.first.longitude;
    var west = points.first.longitude;

    for (final point in points.skip(1)) {
      north = math.max(north, point.latitude);
      south = math.min(south, point.latitude);
      east = math.max(east, point.longitude);
      west = math.min(west, point.longitude);
    }

    return _GeoBounds(north: north, south: south, east: east, west: west);
  }

  final double north;
  final double south;
  final double east;
  final double west;
}

class _TilePoint {
  const _TilePoint({required this.x, required this.y});

  final int x;
  final int y;
}

class _TileRange {
  const _TileRange({
    required this.minX,
    required this.maxX,
    required this.minY,
    required this.maxY,
  });

  final int minX;
  final int maxX;
  final int minY;
  final int maxY;

  int get tileCount => (maxX - minX + 1) * (maxY - minY + 1);

  List<_TilePoint> tiles() {
    return [
      for (var x = minX; x <= maxX; x += 1)
        for (var y = minY; y <= maxY; y += 1) _TilePoint(x: x, y: y),
    ];
  }
}

class _LocalPhotoStorageStats {
  const _LocalPhotoStorageStats({
    required this.photoCount,
    required this.storageBytes,
  });

  final int photoCount;
  final int storageBytes;
}

class _MapStatusBanner extends StatelessWidget {
  const _MapStatusBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        boxShadow: const [
          BoxShadow(
            blurRadius: 12,
            color: Color(0x33000000),
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(Icons.info_outline, color: colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
