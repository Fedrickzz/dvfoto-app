import 'package:dvfoto_app/core/database/app_database.dart';

class AuthSession {
  const AuthSession({
    required this.username,
    required this.loggedInAt,
  });

  final String username;
  final DateTime loggedInAt;
}

class AuthSessionStore {
  const AuthSessionStore({AppDatabase? database}) : _database = database;

  final AppDatabase? _database;

  AppDatabase get _db => _database ?? AppDatabase.instance;

  Future<AuthSession?> loadSession() async {
    final database = await _db.connection;
    final rows = database.select(
      '''
      SELECT username, logged_in_at_millis
      FROM auth_session
      WHERE id = 1
      LIMIT 1;
      ''',
    );

    if (rows.isEmpty) {
      return null;
    }

    final row = rows.single;
    return AuthSession(
      username: row['username'] as String,
      loggedInAt: DateTime.fromMillisecondsSinceEpoch(
        row['logged_in_at_millis'] as int,
      ),
    );
  }

  Future<void> saveSession(String username) async {
    final database = await _db.connection;
    database.execute(
      '''
      INSERT OR REPLACE INTO auth_session (
        id,
        username,
        logged_in_at_millis
      ) VALUES (1, ?, ?);
      ''',
      [username, DateTime.now().millisecondsSinceEpoch],
    );
  }

  Future<void> clearSession() async {
    final database = await _db.connection;
    database.execute('DELETE FROM auth_session WHERE id = 1;');
  }
}
