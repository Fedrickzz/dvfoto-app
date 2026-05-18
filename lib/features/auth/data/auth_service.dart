import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import 'package:dvfoto_app/features/gestion/users/data/user_cache_store.dart';
import 'package:dvfoto_app/features/gestion/users/data/user_directory_repository.dart';
import 'package:dvfoto_app/features/gestion/users/domain/app_user.dart';

abstract class AuthService {
  Future<String> signIn({required String username, required String password});

  Future<void> signOut();
}

class AutoAuthService implements AuthService {
  const AutoAuthService({
    this.firebaseAuthService = const FirebaseAuthService(),
    this.cachedAuthService = const CachedAuthService(),
  });

  final FirebaseAuthService firebaseAuthService;
  final CachedAuthService cachedAuthService;

  @override
  Future<String> signIn({
    required String username,
    required String password,
  }) async {
    if (Firebase.apps.isNotEmpty) {
      try {
        return await firebaseAuthService.signIn(
          username: username,
          password: password,
        );
      } on FirebaseAuthException catch (error) {
        if (!_isOfflineAuthError(error) ||
            !await _hasCachedCredentials(
              username: username,
              password: password,
            )) {
          rethrow;
        }

        return cachedAuthService.signIn(username: username, password: password);
      }
    }

    return cachedAuthService.signIn(username: username, password: password);
  }

  @override
  Future<void> signOut() async {
    if (Firebase.apps.isNotEmpty) {
      await firebaseAuthService.signOut();
    }
  }

  bool _isOfflineAuthError(FirebaseAuthException error) {
    return error.code == 'network-request-failed' ||
        error.code == 'timeout' ||
        error.code == 'internal-error';
  }

  Future<bool> _hasCachedCredentials({
    required String username,
    required String password,
  }) {
    return cachedAuthService.userCacheStore.hasValidCachedCredentials(
      email: username,
      password: password,
    );
  }
}

class FirebaseAuthService implements AuthService {
  const FirebaseAuthService({
    this.userDirectoryRepository = const UserDirectoryRepository(),
    this.userCacheStore = const UserCacheStore(),
  });

  final UserDirectoryRepository userDirectoryRepository;
  final UserCacheStore userCacheStore;

  @override
  Future<String> signIn({
    required String username,
    required String password,
  }) async {
    final credential = await FirebaseAuth.instance.signInWithEmailAndPassword(
      email: username,
      password: password,
    );

    final userEmail = credential.user?.email ?? username;
    final appUser = AppUser(uid: credential.user?.uid, email: userEmail);
    await userDirectoryRepository.saveUserProfile(appUser);
    await userCacheStore.cacheCredentials(
      uid: credential.user?.uid,
      email: userEmail,
      password: password,
    );

    return userEmail;
  }

  @override
  Future<void> signOut() {
    return FirebaseAuth.instance.signOut();
  }
}

class CachedAuthService implements AuthService {
  const CachedAuthService({this.userCacheStore = const UserCacheStore()});

  final UserCacheStore userCacheStore;

  @override
  Future<String> signIn({
    required String username,
    required String password,
  }) async {
    if (Firebase.apps.isEmpty) {
      await userCacheStore.cacheCredentials(
        email: username,
        password: password,
      );
      return username;
    }

    final isCachedUser = await userCacheStore.hasValidCachedCredentials(
      email: username,
      password: password,
    );
    if (!isCachedUser) {
      throw FirebaseAuthException(
        code: 'offline-login-unavailable',
        message: 'No hay credenciales locales para este usuario.',
      );
    }

    return username;
  }

  @override
  Future<void> signOut() async {}
}
