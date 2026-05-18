import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import 'package:dvfoto_app/firebase_options.dart';
import 'package:dvfoto_app/features/gestion/users/data/user_cache_store.dart';
import 'package:dvfoto_app/features/gestion/users/domain/app_user.dart';

class UserDirectoryRepository {
  const UserDirectoryRepository({
    this.cacheStore = const UserCacheStore(),
    FirebaseFirestore? firestore,
  }) : _firestore = firestore;

  final UserCacheStore cacheStore;
  final FirebaseFirestore? _firestore;

  bool get isRemoteAvailable => Firebase.apps.isNotEmpty;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  Future<List<AppUser>> loadUsers() async {
    if (!isRemoteAvailable) {
      return cacheStore.loadUsers();
    }

    try {
      final snapshot = await _collection().orderBy('email').get();
      final users = snapshot.docs.map(_userFromDocument).toList(growable: false);
      await cacheStore.saveUsers(users);
      return users;
    } catch (_) {
      return cacheStore.loadUsers();
    }
  }

  Stream<List<AppUser>> watchUsers() async* {
    yield await cacheStore.loadUsers();

    if (!isRemoteAvailable) {
      return;
    }

    yield* _collection().orderBy('email').snapshots().asyncMap((snapshot) async {
      final users = snapshot.docs.map(_userFromDocument).toList(growable: false);
      await cacheStore.saveUsers(users);
      return users;
    });
  }

  Future<void> saveUserProfile(AppUser user) async {
    await cacheStore.saveUser(user);

    if (!isRemoteAvailable) {
      return;
    }

    await _collection().doc(_profileIdFor(user)).set({
      'uid': user.uid,
      'email': user.email.trim().toLowerCase(),
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<AppUser> createUser(AppUser user) async {
    if (!isRemoteAvailable) {
      await cacheStore.saveUser(user);
      return user;
    }

    final createdUser = await _createFirebaseAuthUser(user);
    await saveUserProfile(createdUser);
    return createdUser;
  }

  Future<AppUser> _createFirebaseAuthUser(AppUser user) async {
    final secondaryApp = await Firebase.initializeApp(
      name: 'user-management-${DateTime.now().microsecondsSinceEpoch}',
      options: DefaultFirebaseOptions.currentPlatform,
    );

    try {
      final auth = FirebaseAuth.instanceFor(app: secondaryApp);
      final credential = await auth.createUserWithEmailAndPassword(
        email: user.email.trim(),
        password: user.password,
      );
      await auth.signOut();

      return AppUser(
        uid: credential.user?.uid,
        email: credential.user?.email ?? user.email.trim(),
      );
    } finally {
      await secondaryApp.delete();
    }
  }

  String _profileIdFor(AppUser user) {
    final uid = user.uid;
    if (uid != null && uid.trim().isNotEmpty) {
      return uid;
    }

    return user.email.trim().toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9_-]+'),
      '_',
    );
  }

  AppUser _userFromDocument(
    QueryDocumentSnapshot<Map<String, dynamic>> document,
  ) {
    final data = document.data();
    return AppUser(
      uid: data['uid'] as String? ?? document.id,
      email: data['email'] as String? ?? document.id,
    );
  }

  CollectionReference<Map<String, dynamic>> _collection() {
    return _db.collection('users');
  }
}
