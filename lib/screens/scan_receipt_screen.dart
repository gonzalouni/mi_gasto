import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/receipt.dart';
import '../services/receipt_image_store.dart';
import '../services/receipt_ocr_service.dart';
import '../utils/receipt_parser.dart';
import '../widgets/app_icon.dart';
import 'receipt_review_screen.dart';

class ScanReceiptScreen extends StatefulWidget {
  const ScanReceiptScreen({super.key});

  @override
  State<ScanReceiptScreen> createState() => _ScanReceiptScreenState();
}

class _ScanReceiptScreenState extends State<ScanReceiptScreen> {
  final ImagePicker _picker = ImagePicker();
  final ReceiptOcrService _ocr = ReceiptOcrService();

  String? _imagePath;
  bool _busy = false;
  String? _error;

  Future<void> _pick(ImageSource source) async {
    if (_busy) return;
    try {
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 2200,
        imageQuality: 90,
      );
      if (picked == null) return;
      setState(() {
        _imagePath = picked.path;
        _error = null;
      });
      await _process();
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'No se pudo abrir la cámara o galería: $error');
    }
  }

  Future<void> _process() async {
    final path = _imagePath;
    if (path == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });

    String? storedPath;
    try {
      storedPath = await ReceiptImageStore.save(path);
      final rawText = await _ocr.recognizeText(storedPath);
      if (rawText.trim().isEmpty) {
        throw Exception('No se detectó texto en la imagen.');
      }
      final parsed =
          ReceiptParser.parse(rawText).copyWith(imagePath: storedPath);
      if (!mounted) return;
      setState(() => _busy = false);

      final edited = await Navigator.of(context).push<ParsedReceipt>(
        MaterialPageRoute(
          builder: (_) => ReceiptReviewScreen(parsed: parsed),
        ),
      );
      if (!mounted) return;
      if (edited == null) {
        await ReceiptImageStore.delete(storedPath);
        return;
      }
      Navigator.of(context).pop(edited);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'No se pudo leer el recibo: $error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const AppIcon('arrowLeft'),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text('Escanear recibo'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_imagePath != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.file(
                File(_imagePath!),
                height: 260,
                width: double.infinity,
                fit: BoxFit.cover,
              ),
            ),
          if (_imagePath != null) const SizedBox(height: 16),
          if (_busy)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Column(
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 12),
                  Text('Leyendo el recibo...'),
                ],
              ),
            ),
          if (_error != null)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    const AppIcon('infoCircle', size: 20),
                    const SizedBox(width: 8),
                    Expanded(child: Text(_error!)),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          Text(
            'Toma una foto nítida de la boleta o factura. '
            'El texto se lee en tu teléfono y luego puedes corregir los datos.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _busy ? null : () => _pick(ImageSource.camera),
            icon: const AppIcon('camera', size: 20),
            label: const Text('Tomar foto'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _busy ? null : () => _pick(ImageSource.gallery),
            icon: const AppIcon('gallery', size: 20),
            label: const Text('Elegir de galería'),
          ),
          if (_imagePath != null && !_busy) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: _process,
              icon: const AppIcon('refresh', size: 18),
              label: const Text('Procesar de nuevo'),
            ),
          ],
        ],
      ),
    );
  }
}
