import 'package:flutter/foundation.dart';

import '../db/database_helper.dart';
import '../models/receipt.dart';

class ReceiptsProvider extends ChangeNotifier {
  List<Receipt> _receipts = [];

  List<Receipt> get receipts => _receipts;

  Future<void> load() async {
    _receipts = await DatabaseHelper.instance.getReceipts();
    notifyListeners();
  }

  Receipt? forTransaction(String transactionId) {
    for (final receipt in _receipts) {
      if (receipt.transactionId == transactionId) return receipt;
    }
    return null;
  }

  Future<void> add(Receipt receipt) async {
    await DatabaseHelper.instance.insertReceipt(receipt);
    await load();
  }

  Future<void> update(Receipt receipt) async {
    await DatabaseHelper.instance.updateReceipt(receipt);
    await load();
  }

  Future<void> remove(String id) async {
    await DatabaseHelper.instance.deleteReceipt(id);
    await load();
  }
}
