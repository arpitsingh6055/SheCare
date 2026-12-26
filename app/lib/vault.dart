import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';

import 'domain.dart';
import 'backup.dart';

List<int> randomBytes(int n) {
  final r = Random.secure();
  return List.generate(n, (_) => r.nextInt(256));
}

Future<List<int>> derivePin(Map<String, String> input) async =>
    (await Argon2id(
          parallelism: 1,
          memory: 19456,
          iterations: 2,
          hashLength: 32,
        ).deriveKey(
          secretKey: SecretKey(utf8.encode(input['pin']!)),
          nonce: base64Decode(input['salt']!),
        ))
        .extractBytes();

/// App PINs are 4 to 12 digits. Four is allowed for convenience; the
/// Argon2id key derivation and the retry delay are what slow down guessing.
final pinPattern = RegExp(r'^\d{4,12}$');

/// New PINs (onboarding, Settings) are exactly 4 digits. Longer PINs set by
/// earlier versions still unlock ([pinPattern]) until the user changes them.
final newPinPattern = RegExp(r'^\d{4}$');

class Vault {
  final storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(
      resetOnError: false,
      storageNamespace: 'avela_pin',
    ),
  );
  final biometric = const FlutterSecureStorage(
    aOptions: AndroidOptions.biometric(
      resetOnError: false,
      storageNamespace: 'avela_biometric',
      enforceBiometrics: true,
      requireBiometricsPerOperation: true,
      biometricType: AndroidBiometricType.strongBiometricOnly,
      biometricPromptTitle: 'Unlock SheCare',
    ),
  );
  Database? _db;
  String? _key;
  String _dbName = 'avela.db';
  int _generation = 0;
  bool get isOpen => _db != null;
  /// True once a private space exists, with or without an app PIN.
  Future<bool> exists() async =>
      await storage.containsKey(key: 'envelope') ||
      await storage.containsKey(key: 'deviceKey');

  /// True when the database key is wrapped by the app PIN (app lock on).
  /// Without a PIN the key is held only in Android Keystore-backed storage, so
  /// records are still encrypted at rest but anyone using the unlocked phone
  /// can open the app.
  Future<bool> hasPin() async => await storage.containsKey(key: 'envelope');

  Future<String> _databaseName() async {
    final envelope = await storage.read(key: 'envelope');
    if (envelope != null) {
      return (jsonDecode(envelope) as Map)['database'] as String? ?? 'avela.db';
    }
    final device = await storage.read(key: 'deviceKey');
    if (device != null) {
      return (jsonDecode(device) as Map)['database'] as String? ?? 'avela.db';
    }
    return 'avela.db';
  }

  /// Creates the encrypted space without an app PIN.
  Future<void> createWithoutPin() async {
    if (await exists()) throw StateError('Vault already exists');
    final key = base64Encode(randomBytes(32));
    await storage.write(key: 'deviceKey', value: jsonEncode({'key': key, 'database': 'avela.db'}));
    await _open(key);
  }

  /// Opens the space when no app PIN is set.
  Future<void> openWithoutPin() async {
    final device = await storage.read(key: 'deviceKey');
    if (device == null) throw StateError('Use your app PIN');
    await _open((jsonDecode(device) as Map)['key'] as String);
  }

  Future<Map<String, String>> _wrap(String pin, String key, String database) async {
    final salt = base64Encode(randomBytes(16));
    final derived = await compute(derivePin, {'pin': pin, 'salt': salt});
    final box = await AesGcm.with256bits().encrypt(utf8.encode(key), secretKey: SecretKey(derived));
    return {'salt': salt, 'box': base64Encode(box.concatenation()), 'database': database};
  }

  /// Turns the app lock on, or changes the PIN. The space must be open.
  Future<void> setPin(String pin) async {
    if (_key == null) throw StateError('Unlock first');
    if (!newPinPattern.hasMatch(pin)) throw ArgumentError('Use 4 digits');
    await storage.write(key: 'envelope', value: jsonEncode(await _wrap(pin, _key!, _dbName)));
    await storage.write(key: 'pinLength', value: '${pin.length}');
    await storage.delete(key: 'deviceKey');
    await storage.delete(key: 'attempts');
    await storage.delete(key: 'retryAfter');
  }

  /// Turns the app lock off. Biometric unlock is switched off with it.
  Future<void> removePin() async {
    if (_key == null) throw StateError('Unlock first');
    await storage.write(key: 'deviceKey', value: jsonEncode({'key': _key, 'database': _dbName}));
    await storage.delete(key: 'envelope');
    await storage.delete(key: 'pinLength');
    if (await hasBiometric()) await enableBiometric(false);
  }

  /// Length of the app PIN, so the lock screen can open as soon as that many
  /// digits are typed. Null for a PIN set before this was recorded; it is
  /// filled in on the next successful unlock.
  /// When the wrong-PIN delay ends, or null when unlocking is allowed now.
  Future<DateTime?> lockedUntil() async {
    final until = int.tryParse(await storage.read(key: 'retryAfter') ?? '') ?? 0;
    final t = DateTime.fromMillisecondsSinceEpoch(until);
    return t.isAfter(DateTime.now()) ? t : null;
  }

  Future<int?> pinLength() async => int.tryParse(await storage.read(key: 'pinLength') ?? '');
  Future<void> create(String pin) async {
    final generation = _generation;
    if (await exists()) throw StateError('Vault already exists');
    if (!newPinPattern.hasMatch(pin)) {
      throw ArgumentError('Use 4 digits');
    }
    final salt = base64Encode(randomBytes(16));
    final key = base64Encode(randomBytes(32));
    final derived = await compute(derivePin, {'pin': pin, 'salt': salt});
    final box = await AesGcm.with256bits().encrypt(
      utf8.encode(key),
      secretKey: SecretKey(derived),
    );
    await storage.write(
      key: 'envelope',
      value: jsonEncode({
        'salt': salt,
        'box': base64Encode(box.concatenation()),
        'database': 'avela.db',
      }),
    );
    await storage.write(key: 'pinLength', value: '${pin.length}');
    await _open(key);
    if (generation != _generation) {
      await lock();
      throw StateError('Your space was created. Unlock to continue.');
    }
  }

  Future<void> unlock(String pin) async {
    final generation = _generation;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final until =
        int.tryParse(await storage.read(key: 'retryAfter') ?? '0') ?? 0;
    if (nowMs < until) {
      final secs = ((until - nowMs) / 1000).ceil();
      final wait = secs >= 60
          ? 'about ${(secs / 60).ceil()} minute${(secs / 60).ceil() == 1 ? '' : 's'}'
          : '$secs second${secs == 1 ? '' : 's'}';
      throw StateError('Too many tries. Wait $wait, then try again.');
    }
    final envelope = jsonDecode(
      (await storage.read(key: 'envelope'))!,
    ) as Map<String, dynamic>;
    final derived = await compute(derivePin, {
      'pin': pin,
      'salt': envelope['salt'] as String,
    });
    String key;
    try {
      key = utf8.decode(
        await AesGcm.with256bits().decrypt(
          SecretBox.fromConcatenation(
            base64Decode(envelope['box'] as String),
            nonceLength: 12,
            macLength: 16,
          ),
          secretKey: SecretKey(derived),
        ),
      );
    } on SecretBoxAuthenticationError {
      final attempts =
          (int.tryParse(await storage.read(key: 'attempts') ?? '0') ?? 0) + 1;
      await storage.write(key: 'attempts', value: '$attempts');
      if (attempts >= 3) {
        await storage.write(
          key: 'retryAfter',
          value:
              '${DateTime.now().millisecondsSinceEpoch + min(300, 5 * (1 << min(attempts - 3, 6))) * 1000}',
        );
      }
      throw StateError(
        attempts >= 3 ? 'Wrong PIN. Wait a few seconds, then try again.' : 'Wrong PIN. Try again.',
      );
    }
    if (generation != _generation) throw StateError('App locked. Try again.');
    await _open(key);
    if (generation != _generation) {
      await lock();
      throw StateError('App locked');
    }
    await storage.delete(key: 'attempts');
    await storage.delete(key: 'retryAfter');
    await storage.write(key: 'pinLength', value: '${pin.length}');
  }

  Future<void> _open(String key) async {
    _dbName = await _databaseName();
    _db = await openDatabase(
      '${await getDatabasesPath()}/$_dbName',
      password: key,
      version: 1,
      onCreate: (db, version) async {
        await db.execute(
          'CREATE TABLE logs(date TEXT PRIMARY KEY, body TEXT NOT NULL)',
        );
        await db.execute(
          'CREATE TABLE settings(name TEXT PRIMARY KEY, body TEXT NOT NULL)',
        );
      },
    );
    _key = key;
  }

  Future<void> lock() async {
    _generation++;
    final db = _db;
    _db = null;
    _key = null;
    await db?.close();
  }

  Future<void> enableBiometric(bool value) async {
    if (value) {
      if (_key == null) throw StateError('Unlock first');
      await biometric.write(key: 'databaseKey', value: _key!);
      await storage.write(key: 'bioEnabled', value: 'yes');
    } else {
      await biometric.delete(key: 'databaseKey');
      await storage.delete(key: 'bioEnabled');
    }
  }

  Future<bool> hasBiometric() async =>
      await storage.read(key: 'bioEnabled') == 'yes';
  Future<void> unlockBiometric() async {
    final key = await biometric.read(key: 'databaseKey');
    if (key == null) throw StateError('Use your app PIN');
    await _open(key);
  }

  Future<List<DailyLog>> logs() async =>
      (await _db!.query('logs', orderBy: 'date DESC'))
          .map(
            (r) => DailyLog.fromJson(
              jsonDecode(r['body'] as String) as Map<String, dynamic>,
            ),
          )
          .toList();
  Future<void> save(DailyLog log) async {
    if (log.pain < 0 ||
        log.pain > 10 ||
        civilDate(log.date).isAfter(day(DateTime.now()))) {
      throw ArgumentError('Invalid log');
    }
    await _db!.insert('logs', {
      'date': log.date,
      'body': jsonEncode(log.toJson()),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> delete(String date) async {
    await _db!.delete('logs', where: 'date = ?', whereArgs: [date]);
  }

  /// Writes and deletes several day records as one transaction, so a period
  /// edit (and its undo) is never left half applied.
  Future<void> saveAll(List<DailyLog> save, List<String> delete) async {
    final db = _db;
    if (db == null) {
      // Test doubles override save/delete without a database.
      for (final l in save) {
        await this.save(l);
      }
      for (final d in delete) {
        await this.delete(d);
      }
      return;
    }
    for (final log in save) {
      if (log.pain < 0 || log.pain > 10 || civilDate(log.date).isAfter(day(DateTime.now()))) {
        throw ArgumentError('Invalid log');
      }
    }
    await db.transaction((tx) async {
      for (final log in save) {
        await tx.insert('logs', {'date': log.date, 'body': jsonEncode(log.toJson())}, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final d in delete) {
        await tx.delete('logs', where: 'date = ?', whereArgs: [d]);
      }
    });
  }

  Future<Map<String, dynamic>> settings() async => {
    for (final row in await _db!.query('settings'))
      row['name'] as String: jsonDecode(row['body'] as String),
  };
  Future<void> set(String name, dynamic value) async {
    if (value == null) {
      await _db!.delete('settings', where: 'name = ?', whereArgs: [name]);
      return;
    }
    await _db!.insert('settings', {
      'name': name,
      'body': jsonEncode(value),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<Map<String, dynamic>> snapshot() async => _db!.transaction(
    (tx) async => {
      'schema': 1,
      'created': DateTime.now().toUtc().toIso8601String(),
      'logs': (await tx.query(
        'logs',
        orderBy: 'date',
      )).map((r) => jsonDecode(r['body'] as String)).toList(),
      'settings': {
        for (final r in await tx.query('settings'))
          if (r['name'] != 'backupKey')
            r['name'] as String: jsonDecode(r['body'] as String),
      },
    },
  );
  Future<void> restore(Map<String, dynamic> payload) async {
    BackupCodec.validate(payload);
    final s = BackupCodec.restoredSettings(payload['settings'] as Map);
    // One encrypted SQLite transaction: interruption rolls back the replacement.
    await _db!.transaction((tx) async {
      await tx.delete('logs');
      await tx.delete('settings');
      for (final row in payload['logs'] as List) {
        await tx.insert('logs', {'date': row['date'], 'body': jsonEncode(row)});
      }
      for (final e in s.entries) {
        await tx.insert('settings', {
          'name': e.key,
          'body': jsonEncode(e.value),
        });
      }
    });
    if (await hasBiometric()) await enableBiometric(false);
  }

  Future<void> erase() async {
    await lock();
    await deleteDatabase('${await getDatabasesPath()}/$_dbName');
    if (await hasBiometric()) {
      try {
        await biometric.delete(key: 'databaseKey');
      } catch (_) {
        /* The database file has been deleted even if a biometric key is invalidated. */
      }
    }
    await storage.deleteAll();
  }

  Future<void> recover(Map<String, dynamic> payload, String pin) async {
    BackupCodec.validate(payload);
    if (!newPinPattern.hasMatch(pin)) {
      throw ArgumentError('Invalid PIN');
    }
    final generation = _generation;
    final oldName = await _databaseName();
    final newName = 'avela-${DateTime.now().microsecondsSinceEpoch}.db';
    final folder = await getDatabasesPath();
    final newKey = base64Encode(randomBytes(32));
    final salt = base64Encode(randomBytes(16));
    final derived = await compute(derivePin, {'pin': pin, 'salt': salt});
    final box = await AesGcm.with256bits().encrypt(
      utf8.encode(newKey),
      secretKey: SecretKey(derived),
    );
    final fresh = await openDatabase(
      '$folder/$newName',
      password: newKey,
      version: 1,
      onCreate: (db, _) async {
        await db.execute(
          'CREATE TABLE logs(date TEXT PRIMARY KEY, body TEXT NOT NULL)',
        );
        await db.execute(
          'CREATE TABLE settings(name TEXT PRIMARY KEY, body TEXT NOT NULL)',
        );
      },
    );
    try {
      await fresh.transaction((tx) async {
        for (final row in payload['logs'] as List) {
          await tx.insert('logs', {
            'date': row['date'],
            'body': jsonEncode(row),
          });
        }
        for (final e in BackupCodec.restoredSettings(
          payload['settings'] as Map,
        ).entries) {
          await tx.insert('settings', {
            'name': e.key,
            'body': jsonEncode(e.value),
          });
        }
      });
      // Commit only after the replacement database is complete. The old envelope
      // remains usable if validation, derivation or population fails.
      await storage.write(
        key: 'envelope',
        value: jsonEncode({
          'salt': salt,
          'box': base64Encode(box.concatenation()),
          'database': newName,
        }),
      );
    } catch (_) {
      await fresh.close();
      await deleteDatabase('$folder/$newName');
      rethrow;
    }
    await _db?.close();
    _db = fresh;
    _key = newKey;
    _dbName = newName;
    await storage.delete(key: 'deviceKey');
    await storage.delete(key: 'bioEnabled');
    await storage.delete(key: 'attempts');
    await storage.delete(key: 'retryAfter');
    await storage.write(key: 'pinLength', value: '${pin.length}');
    await deleteDatabase('$folder/$oldName');
    if (generation != _generation) await lock();
  }
}
