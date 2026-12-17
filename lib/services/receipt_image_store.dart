import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

class ReceiptImageStore {
  static Future<String> save(String sourcePath) async {
    final documents = await getApplicationDocumentsDirectory();
    final directory = Directory(p.join(documents.path, 'receipts'));
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    final extension =
        p.extension(sourcePath).isEmpty ? '.jpg' : p.extension(sourcePath);
    final destination = File(
      p.join(directory.path, '${const Uuid().v4()}$extension'),
    );
    await File(sourcePath).copy(destination.path);
    return destination.path;
  }

  static Future<void> delete(String? path) async {
    if (path == null || path.isEmpty) return;
    final file = File(path);
    if (await file.exists()) {
      await file.delete();
    }
  }
}
