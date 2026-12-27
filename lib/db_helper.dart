import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

class DBHelper {
  static Database? _db;

  static Future<Database> get database async {
    if (_db != null) return _db!;
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'kade_stock.db');

    _db = await openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE items(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            price REAL NOT NULL,
            qty INTEGER NOT NULL
          )
        ''');
      },
    );
    return _db!;
  }

  static Future<int> insertItem(String name, double price, int qty) async {
    final db = await database;
    return db.insert('items', {'name': name, 'price': price, 'qty': qty});
  }

  static Future<List>> getItems() async {
    final db = await database;
    return db.query('items', orderBy: 'id DESC');
  }

  static Future<int> updateQty(int id, int qty) async {
    final db = await database;
    return db.update('items', {'qty': qty}, where: 'id = ?', whereArgs: [id]);
  }

  static Future<int> deleteItem(int id) async {
    final db = await database;
    return db.delete('items', where: 'id = ?', whereArgs: [id]);
  }
}
