import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';

class RemoteParcelViewedState {
  const RemoteParcelViewedState({
    required this.parcelId,
    required this.refcat,
    required this.isNotViewed,
    required this.hasPhotos,
    required this.photoCount,
    required this.photoSummaries,
    required this.updatedBy,
    required this.updatedAt,
  });

  final String parcelId;
  final String refcat;
  final bool isNotViewed;
  final bool hasPhotos;
  final int photoCount;
  final List<RemoteParcelPhotoSummary> photoSummaries;
  final String updatedBy;
  final DateTime updatedAt;
}

class RemoteParcelPhotoSummary {
  const RemoteParcelPhotoSummary({
    required this.username,
    required this.photoNames,
  });

  final String username;
  final List<String> photoNames;
}

class FieldPhotoParcelRemoteStateStore {
  const FieldPhotoParcelRemoteStateStore({FirebaseFirestore? firestore})
    : _firestore = firestore;

  final FirebaseFirestore? _firestore;

  bool get isAvailable => Firebase.apps.isNotEmpty;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  Stream<List<RemoteParcelViewedState>> watchViewedStates({
    required String municipalityId,
  }) {
    if (!isAvailable) {
      return const Stream.empty();
    }

    return _collection(municipalityId).snapshots().map((snapshot) {
      return snapshot.docs.map(_stateFromDocument).toList(growable: false);
    });
  }

  Future<List<RemoteParcelViewedState>> loadViewedStates({
    required String municipalityId,
  }) async {
    if (!isAvailable) {
      return const [];
    }

    final snapshot = await _collection(municipalityId).get();
    return snapshot.docs.map(_stateFromDocument).toList(growable: false);
  }

  Future<void> saveViewedState({
    required String municipalityId,
    required String parcelId,
    required String refcat,
    required bool isNotViewed,
    required String updatedBy,
  }) async {
    if (!isAvailable) {
      return;
    }

    await _collection(municipalityId).doc(parcelId).set({
      'refcat': refcat,
      'is_not_viewed': isNotViewed,
      'updated_by': updatedBy,
      'updated_at': FieldValue.serverTimestamp(),
    });
  }

  Future<void> saveParcelPhotoState({
    required String municipalityId,
    required String parcelId,
    required String refcat,
    required String username,
    required int photoCount,
    required List<String> photoNames,
  }) async {
    if (!isAvailable) {
      return;
    }

    await _collection(municipalityId).doc(parcelId).set({
      'refcat': refcat,
      'photo_users': {_safeUserKey(username): photoCount.clamp(0, 1 << 31)},
      'photo_names_by_user': {
        _safeUserKey(username): {'username': username, 'names': photoNames},
      },
      'photo_updated_by': username,
      'photo_updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  CollectionReference<Map<String, dynamic>> _collection(String municipalityId) {
    return _db
        .collection('municipalities')
        .doc(municipalityId)
        .collection('parcel_states');
  }

  RemoteParcelViewedState _stateFromDocument(
    QueryDocumentSnapshot<Map<String, dynamic>> document,
  ) {
    final data = document.data();
    final updatedAt = data['updated_at'];
    return RemoteParcelViewedState(
      parcelId: document.id,
      refcat: data['refcat'] as String? ?? '',
      isNotViewed: data['is_not_viewed'] as bool? ?? false,
      hasPhotos: _hasPhotos(data['photo_users']),
      photoCount: _photoCount(data['photo_users']),
      photoSummaries: _photoSummaries(data['photo_names_by_user']),
      updatedBy: data['updated_by'] as String? ?? '',
      updatedAt: updatedAt is Timestamp
          ? updatedAt.toDate()
          : DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  bool _hasPhotos(Object? value) {
    if (value is! Map) {
      return false;
    }

    return value.values.any((photoCount) {
      if (photoCount is int) {
        return photoCount > 0;
      }
      if (photoCount is num) {
        return photoCount > 0;
      }
      return false;
    });
  }

  int _photoCount(Object? value) {
    if (value is! Map) {
      return 0;
    }

    var total = 0;
    for (final photoCount in value.values) {
      if (photoCount is int) {
        total += photoCount;
      } else if (photoCount is num) {
        total += photoCount.toInt();
      }
    }
    return total;
  }

  List<RemoteParcelPhotoSummary> _photoSummaries(Object? value) {
    if (value is! Map) {
      return const [];
    }

    final summaries = <RemoteParcelPhotoSummary>[];
    for (final entry in value.entries) {
      final data = entry.value;
      if (data is! Map) {
        continue;
      }

      final names = data['names'];
      final photoNames = names is List
          ? names.whereType<String>().toList(growable: false)
          : const <String>[];
      if (photoNames.isEmpty) {
        continue;
      }

      summaries.add(
        RemoteParcelPhotoSummary(
          username: data['username'] as String? ?? entry.key.toString(),
          photoNames: photoNames,
        ),
      );
    }
    summaries.sort((a, b) => a.username.compareTo(b.username));
    return summaries;
  }

  String _safeUserKey(String username) {
    return username.trim().replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');
  }
}
