import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

class Minum {
  final DateTime waktu;
  final int ml;
  const Minum(this.waktu, this.ml);
}

class Pengaturan {
  final bool aktif;
  final int interval; // menit
  final int mulai; // jam
  final int selesai; // jam
  const Pengaturan([
    this.aktif = true,
    this.interval = 5,
    this.mulai = 7,
    this.selesai = 22,
  ]);
}

class AppDb {
  static Database? _db;

  static Future<Database> get db async => _db ??= await _buka();

  static Future<Database> _buka() async {
    return openDatabase(
      join(await getDatabasesPath(), 'hydrosense.db'),
      version: 2,
      onCreate: (db, version) async {
        // waktu dibuat UNIQUE supaya data sinkron dari ESP32 tidak dobel.
        await db.execute(
          'CREATE TABLE minum (waktu INTEGER NOT NULL UNIQUE, ml INTEGER NOT NULL)',
        );
        await db.execute('CREATE TABLE botol (sisa INTEGER NOT NULL)');
        await db.insert('botol', {'sisa': 600});
        await _buatTabelAtur(db);
      },
      // Untuk database lama yang sudah terpasang di HP.
      onUpgrade: (db, lama, baru) => _buatTabelAtur(db),
    );
  }

  static Future<void> _buatTabelAtur(Database db) async {
    await db.execute(
      'CREATE TABLE atur (aktif INTEGER, jeda INTEGER, mulai INTEGER, selesai INTEGER)',
    );
    await db.insert('atur', {'aktif': 1, 'jeda': 5, 'mulai': 7, 'selesai': 22});
  }

  static Future<Pengaturan> pengaturan() async {
    final r = (await (await db).query('atur')).first;
    return Pengaturan(
      r['aktif'] == 1,
      r['jeda'] as int,
      r['mulai'] as int,
      r['selesai'] as int,
    );
  }

  static Future<void> simpanPengaturan(Pengaturan p) async {
    await (await db).update('atur', {
      'aktif': p.aktif ? 1 : 0,
      'jeda': p.interval,
      'mulai': p.mulai,
      'selesai': p.selesai,
    });
  }

  // Riwayat sejak waktu tertentu, urut dari yang paling lama.
  static Future<List<Minum>> riwayatSejak(DateTime sejak) async {
    final rows = await (await db).query(
      'minum',
      where: 'waktu >= ?',
      whereArgs: [sejak.millisecondsSinceEpoch],
      orderBy: 'waktu',
    );
    return [
      for (final r in rows)
        Minum(
          DateTime.fromMillisecondsSinceEpoch(r['waktu'] as int),
          r['ml'] as int,
        ),
    ];
  }

  static Future<int> sisa() async {
    final rows = await (await db).query('botol');
    return rows.first['sisa'] as int;
  }

  static Future<void> simpanSisa(int ml) async {
    await (await db).update('botol', {'sisa': ml});
  }

  // Catat minum dan kurangi isi botol sekaligus.
  static Future<void> catatMinum(Minum m, int sisaBaru) async {
    await (await db).transaction((txn) async {
      await txn.insert(
        'minum',
        {'waktu': m.waktu.millisecondsSinceEpoch, 'ml': m.ml},
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      await txn.update('botol', {'sisa': sisaBaru});
    });
  }

  static Future<void> reset() async {
    await (await db).transaction((txn) async {
      await txn.delete('minum');
      await txn.update('botol', {'sisa': 600});
    });
  }

  static Future<bool> catatDariAlat(Minum m, String id) async {
    // Kita gunakan waktu sebagai kunci unik (UNIQUE) untuk mencegah data ganda.
    final res = await (await db).insert(
      'minum',
      {'waktu': m.waktu.millisecondsSinceEpoch, 'ml': m.ml},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    return res > 0;
  }
}