import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

final FlutterLocalNotificationsPlugin notificationsPlugin =
    FlutterLocalNotificationsPlugin();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
  const initSettings = InitializationSettings(android: androidInit);
  await notificationsPlugin.initialize(initSettings);

  final androidPlugin =
      notificationsPlugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
  await androidPlugin?.requestNotificationsPermission();

  runApp(const KadeStockApp());
}

class StockItem {
  final int? id;
  final String name;
  final String code;
  final int qty;

  StockItem({
    this.id,
    required this.name,
    required this.code,
    required this.qty,
  });

  factory StockItem.fromMap(Map<String, dynamic> map) {
    return StockItem(
      id: map['id'] as int?,
      name: map['name'] as String,
      code: map['code'] as String,
      qty: map['qty'] as int,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'name': name,
      'code': code,
      'qty': qty,
    };
  }
}

class DBHelper {
  DBHelper._();
  static final DBHelper instance = DBHelper._();

  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    final dbPath = await getDatabasesPath();
    final path = p.join(dbPath, 'kade_stock.db');
    _db = await openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE items(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            code TEXT NOT NULL,
            qty INTEGER NOT NULL
          )
        ''');
      },
    );
    return _db!;
  }

  Future<List<StockItem>> getItems({String query = ''}) async {
    final db = await database;
    final q = query.trim();
    if (q.isEmpty) {
      final rows = await db.query('items', orderBy: 'id DESC');
      return rows.map(StockItem.fromMap).toList();
    }
    final rows = await db.query(
      'items',
      where: 'name LIKE ? OR code LIKE ?',
      whereArgs: ['%$q%', '%$q%'],
      orderBy: 'id DESC',
    );
    return rows.map(StockItem.fromMap).toList();
  }

  Future<StockItem?> findByCode(String code) async {
    final db = await database;
    final rows = await db.query(
      'items',
      where: 'code = ?',
      whereArgs: [code.trim()],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return StockItem.fromMap(rows.first);
  }

  Future<int> insertItem(StockItem item) async {
    final db = await database;
    return db.insert('items', item.toMap());
  }

  Future<int> updateItem(StockItem item) async {
    final db = await database;
    return db.update(
      'items',
      item.toMap(),
      where: 'id = ?',
      whereArgs: [item.id],
    );
  }

  Future<int> deleteItem(int id) async {
    final db = await database;
    return db.delete('items', where: 'id = ?', whereArgs: [id]);
  }
}

class KadeStockApp extends StatelessWidget {
  const KadeStockApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Kade Stock',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: Colors.teal,
        useMaterial3: true,
      ),
      home: const StockHomePage(),
    );
  }
}

class StockHomePage extends StatefulWidget {
  const StockHomePage({super.key});

  @override
  State<StockHomePage> createState() => _StockHomePageState();
}

class _StockHomePageState extends State<StockHomePage> {
  final TextEditingController _searchController = TextEditingController();
  List<StockItem> _items = [];
  bool _loading = true;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _loadItems();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadItems() async {
    setState(() => _loading = true);
    final list = await DBHelper.instance.getItems(query: _query);
    if (!mounted) return;
    setState(() {
      _items = list;
      _loading = false;
    });
  }

  Future<void> _notifyLowStock(StockItem item) async {
    if (item.qty > 2) return;

    const androidDetails = AndroidNotificationDetails(
      'low_stock_channel',
      'Low Stock Alerts',
      channelDescription: 'Alerts when stock is 2 or less',
      importance: Importance.high,
      priority: Priority.high,
    );
    const details = NotificationDetails(android: androidDetails);

    await notificationsPlugin.show(
      item.id ?? item.code.hashCode,
      'Low Stock Alert: ${item.name}',
      'Remaining quantity: ${item.qty} (Code: ${item.code})',
      details,
    );
  }

  Future<void> _adjustQty(StockItem item, int delta) async {
    final nextQty = item.qty + delta;
    if (nextQty < 0) return;

    final updated = StockItem(
      id: item.id,
      name: item.name,
      code: item.code,
      qty: nextQty,
    );
    await DBHelper.instance.updateItem(updated);
    await _notifyLowStock(updated);
    await _loadItems();
  }

  Future<void> _openItemDialog({StockItem? existing, String? scannedCode}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final codeCtrl =
        TextEditingController(text: scannedCode ?? existing?.code ?? '');
    final qtyCtrl = TextEditingController(text: '${existing?.qty ?? 1}');

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Add Stock Item' : 'Edit Stock Item'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Item Name'),
              ),
              TextField(
                controller: codeCtrl,
                decoration: const InputDecoration(labelText: 'QR / Barcode'),
              ),
              TextField(
                controller: qtyCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Quantity'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (saved != true) return;

    final name = nameCtrl.text.trim();
    final code = codeCtrl.text.trim();
    final qty = int.tryParse(qtyCtrl.text.trim()) ?? 0;
    if (name.isEmpty || code.isEmpty) return;

    if (existing == null) {
      final id = await DBHelper.instance.insertItem(
        StockItem(name: name, code: code, qty: qty),
      );
      final inserted = StockItem(id: id, name: name, code: code, qty: qty);
      await _notifyLowStock(inserted);
    } else {
      final updated = StockItem(
        id: existing.id,
        name: name,
        code: code,
        qty: qty,
      );
      await DBHelper.instance.updateItem(updated);
      await _notifyLowStock(updated);
    }

    await _loadItems();
  }

  Future<void> _scanQR() async {
    final code = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const QRScannerPage()),
    );
    if (code == null || code.trim().isEmpty) return;

    final existing = await DBHelper.instance.findByCode(code);
    if (!mounted) return;

    if (existing != null) {
      await _adjustQty(existing, -1);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Deducted 1 from ${existing.name} (QR: $code)'),
        ),
      );
    } else {
      await _openItemDialog(scannedCode: code.trim());
    }
  }

  Future<void> _deleteItem(StockItem item) async {
    if (item.id == null) return;
    await DBHelper.instance.deleteItem(item.id!);
    await _loadItems();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Kade Stock'),
        actions: [
          IconButton(
            onPressed: _scanQR,
            icon: const Icon(Icons.qr_code_scanner),
            tooltip: 'Scan QR',
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Search by name or QR code...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _query = '');
                          _loadItems();
                        },
                      ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onChanged: (value) {
                setState(() => _query = value);
                _loadItems();
              },
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _items.isEmpty
                    ? const Center(child: Text('No items found'))
                    : ListView.builder(
                        itemCount: _items.length,
                        itemBuilder: (context, index) {
                          final item = _items[index];
                          final isLow = item.qty <= 2;

                          return Card(
                            margin: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            color: isLow ? Colors.red.shade50 : null,
                            child: ListTile(
                              onTap: () => _openItemDialog(existing: item),
                              title: Text(
                                item.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              subtitle: Text('Code: ${item.code}'),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    onPressed: () => _adjustQty(item, -1),
                                    icon: const Icon(Icons.remove_circle_outline),
                                  ),
                                  Text(
                                    '${item.qty}',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: isLow ? Colors.red : null,
                                    ),
                                  ),
                                  IconButton(
                                    onPressed: () => _adjustQty(item, 1),
                                    icon: const Icon(Icons.add_circle_outline),
                                  ),
                                  IconButton(
                                    onPressed: () => _deleteItem(item),
                                    icon: const Icon(Icons.delete_outline),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _openItemDialog(),
        child: const Icon(Icons.add),
      ),
    );
  }
}

class QRScannerPage extends StatefulWidget {
  const QRScannerPage({super.key});

  @override
  State<QRScannerPage> createState() => _QRScannerPageState();
}

class _QRScannerPageState extends State<QRScannerPage> {
  bool _handled = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Scan QR / Barcode')),
      body: MobileScanner(
        onDetect: (capture) {
          if (_handled) return;
          final raw = capture.barcodes.firstOrNull?.rawValue;
          if (raw == null || raw.trim().isEmpty) return;
          _handled = true;
          Navigator.pop(context, raw.trim());
        },
      ),
    );
  }
}
