import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:sqlite3/sqlite3.dart';

import 'package:dvfoto_app/core/database/app_database.dart';
import 'package:dvfoto_app/features/gestion/users/domain/app_user.dart';

class UserCacheStore {
  const UserCacheStore({AppDatabase? database}) : _database = database;

  final AppDatabase? _database;

  AppDatabase get _db => _database ?? AppDatabase.instance;

  Future<List<AppUser>> loadUsers() async {
    final database = await _db.connection;
    _ensureTables(database);
    final rows = database.select(
      '''
      SELECT uid, email
      FROM cached_users
      ORDER BY email COLLATE NOCASE ASC;
      ''',
    );

    return rows.map((row) {
      return AppUser(
        uid: row['uid'] as String?,
        email: row['email'] as String,
      );
    }).toList(growable: false);
  }

  Future<void> saveUsers(List<AppUser> users) async {
    final database = await _db.connection;
    _ensureTables(database);
    final now = DateTime.now().millisecondsSinceEpoch;
    database.execute('BEGIN TRANSACTION;');
    try {
      database.execute('DELETE FROM cached_users;');
      for (final user in users) {
        _upsertUser(database, user, now: now);
      }
      database.execute('COMMIT;');
    } catch (_) {
      database.execute('ROLLBACK;');
      rethrow;
    }
  }

  Future<void> saveUser(AppUser user) async {
    final database = await _db.connection;
    _ensureTables(database);
    _upsertUser(
      database,
      user,
      now: DateTime.now().millisecondsSinceEpoch,
    );
  }

  Future<void> cacheCredentials({
    required String email,
    required String password,
    String? uid,
  }) async {
    final database = await _db.connection;
    _ensureTables(database);
    final now = DateTime.now().millisecondsSinceEpoch;
    final normalizedEmail = email.trim().toLowerCase();
    final salt = _credentialSalt(normalizedEmail);
    final passwordHash = _hashPassword(password, salt);
    database.execute(
      '''
      INSERT OR REPLACE INTO cached_user_credentials (
        email,
        uid,
        password_hash,
        salt,
        updated_at_millis
      ) VALUES (?, ?, ?, ?, ?);
      ''',
      [normalizedEmail, uid, passwordHash, salt, now],
    );
    _upsertUser(
      database,
      AppUser(uid: uid, email: email.trim()),
      now: now,
    );
  }

  Future<bool> hasValidCachedCredentials({
    required String email,
    required String password,
  }) async {
    final database = await _db.connection;
    _ensureTables(database);
    final normalizedEmail = email.trim().toLowerCase();
    final rows = database.select(
      '''
      SELECT password_hash, salt
      FROM cached_user_credentials
      WHERE email = ?
      LIMIT 1;
      ''',
      [normalizedEmail],
    );
    if (rows.isEmpty) {
      return false;
    }

    final row = rows.single;
    final salt = row['salt'] as String;
    final passwordHash = row['password_hash'] as String;
    return _hashPassword(password, salt) == passwordHash;
  }

  void _upsertUser(Database database, AppUser user, {required int now}) {
    final email = user.email.trim();
    if (email.isEmpty) {
      return;
    }

    database.execute(
      '''
      INSERT OR REPLACE INTO cached_users (
        email,
        uid,
        updated_at_millis
      ) VALUES (?, ?, ?);
      ''',
      [email.toLowerCase(), user.uid, now],
    );
  }

  void _ensureTables(Database database) {
    database.execute(
      '''
      CREATE TABLE IF NOT EXISTS cached_users (
        email TEXT PRIMARY KEY,
        uid TEXT,
        updated_at_millis INTEGER NOT NULL
      );
      ''',
    );
    database.execute(
      '''
      CREATE TABLE IF NOT EXISTS cached_user_credentials (
        email TEXT PRIMARY KEY,
        uid TEXT,
        password_hash TEXT NOT NULL,
        salt TEXT NOT NULL,
        updated_at_millis INTEGER NOT NULL
      );
      ''',
    );
  }

  String _credentialSalt(String email) {
    return sha256.convert(utf8.encode('dvfoto:$email')).toString();
  }

  String _hashPassword(String password, String salt) {
    return sha256.convert(utf8.encode('$salt:$password')).toString();
  }
}
