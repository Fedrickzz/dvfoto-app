import 'package:flutter_test/flutter_test.dart';

import 'package:dvfoto_app/features/gestion/users/data/user_cache_store.dart';
import 'package:dvfoto_app/features/gestion/users/domain/app_user.dart';

import '../../../../helpers/test_app.dart';

void main() {
  setUpTestDatabase();

  test('users are cached locally', () async {
    const store = UserCacheStore();

    await store.saveUsers([
      const AppUser(uid: 'uid-1', email: 'ana@dvfoto.es'),
    ]);
    final users = await store.loadUsers();

    expect(users.single.uid, 'uid-1');
    expect(users.single.email, 'ana@dvfoto.es');
  });

  test('cached credentials validate offline login', () async {
    const store = UserCacheStore();

    await store.cacheCredentials(
      uid: 'uid-1',
      email: 'ana@dvfoto.es',
      password: '123456',
    );

    expect(
      await store.hasValidCachedCredentials(
        email: 'ana@dvfoto.es',
        password: '123456',
      ),
      isTrue,
    );
    expect(
      await store.hasValidCachedCredentials(
        email: 'ana@dvfoto.es',
        password: 'wrong',
      ),
      isFalse,
    );
  });
}
