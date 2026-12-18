import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../providers/accounts_provider.dart';
import '../providers/categories_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/transactions_provider.dart';
import '../services/backup_service.dart';
import '../split_vision/providers/split_vision_provider.dart';
import '../widgets/app_icon.dart';
import 'manage_categories_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final split = context.watch<SplitVisionProvider>();
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        if (split.isAuthenticated) ...[
          ListTile(
            leading: const AppIcon('user'),
            title: Text('@${split.currentUsername ?? ''}'),
            subtitle: const Text('Cuenta conectada'),
          ),
          ListTile(
            leading: const AppIcon('phone'),
            title: const Text('Mi número para Yape / Plin'),
            subtitle: Text(
              split.walletPhone.isNotEmpty
                  ? split.walletPhone
                  : 'Sin configurar (tócalo para agregar)',
            ),
            onTap: () => _editWalletPhone(context, split),
          ),
          ListTile(
            leading: const AppIcon('wallet'),
            title: const Text('Mi QR de Yape'),
            subtitle: Text(
              split.hasMyQr
                  ? 'QR guardado · Tus amigos abrirán Yape directo al pago'
                  : 'Sube tu QR de Yape para recibir pagos en 1 toque',
            ),
            trailing: split.hasMyQr
                ? IconButton(
                    tooltip: 'Eliminar QR',
                    icon: const AppIcon('delete'),
                    onPressed: () => _deleteMyQr(context, split),
                  )
                : null,
            onTap: () => _uploadMyQr(context, split),
          ),
          ListTile(
            leading: const AppIcon('logout'),
            title: const Text('Cerrar sesión'),
            subtitle: const Text('Salir de tu cuenta en este teléfono'),
            onTap: () => _confirmLogout(context, split),
          ),
          const Divider(),
        ],
        ListTile(
          leading: const AppIcon('moneyChange'),
          title: const Text('Moneda'),
          subtitle: Text(settings.currency),
          onTap: () => _pickCurrency(context, settings),
        ),
        ListTile(
          leading: const AppIcon('palette'),
          title: const Text('Tema'),
          subtitle: Text(_themeLabel(settings.themeMode)),
          onTap: () => _pickTheme(context, settings),
        ),
        ListTile(
          leading: const AppIcon('calendar'),
          title: const Text('Día de pago'),
          subtitle: Text('Día ${settings.payDay} de cada mes'),
          onTap: () => _pickPayDay(context, settings),
        ),
        ListTile(
          leading: const AppIcon('category'),
          title: const Text('Categorías'),
          subtitle: const Text('Añadir, editar o eliminar categorías'),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const ManageCategoriesScreen()),
          ),
        ),
        const Divider(),
        ListTile(
          leading: const AppIcon('upload'),
          title: const Text('Exportar respaldo'),
          subtitle: const Text('Guarda todos tus datos en un archivo'),
          onTap: () => _exportBackup(context),
        ),
        ListTile(
          leading: const AppIcon('download'),
          title: const Text('Importar respaldo'),
          subtitle: const Text('Restaura datos desde un archivo'),
          onTap: () => _importBackup(context),
        ),
        const Divider(),
        const ListTile(
          leading: AppIcon('infoCircle'),
          title: Text('MiGasto'),
          subtitle: Text('Tus datos se guardan solo en este teléfono.'),
        ),
      ],
    );
  }

  Future<void> _editWalletPhone(
      BuildContext context, SplitVisionProvider split) async {
    final ctrl = TextEditingController(text: split.walletPhone);
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Mi número Yape / Plin'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(
            labelText: 'Número de celular',
            hintText: '999 888 777',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    if (saved == true) {
      await split.setWalletPhone(ctrl.text.trim());
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Número Yape / Plin actualizado.')),
        );
      }
    }
    ctrl.dispose();
  }

  Future<void> _uploadMyQr(
      BuildContext context, SplitVisionProvider split) async {
    final picked = await FilePicker.pickFiles(type: FileType.image);
    if (picked.isEmpty) return;
    final file = picked.first;
    final bytes =
        file.path != null ? await File(file.path!).readAsBytes() : null;
    if (bytes == null || bytes.isEmpty) return;

    final err = await split.uploadMyQr(bytes, file.name);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          err ?? 'QR de Yape guardado. Tus amigos podrán abrir Yape directo.',
        ),
      ),
    );
  }

  Future<void> _deleteMyQr(
      BuildContext context, SplitVisionProvider split) async {
    final err = await split.deleteMyQr();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(err ?? 'QR eliminado.')),
    );
  }

  Future<void> _confirmLogout(
      BuildContext context, SplitVisionProvider split) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Cerrar sesión'),
        content: const Text(
          'Se cerrará tu sesión actual en MiGasto y SplitVision.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text('Cerrar sesión'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await split.logout();
    if (!context.mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _pickCurrency(
      BuildContext context, SettingsProvider settings) async {
    const options = {
      'PEN': 'Sol peruano (S/)',
      'USD': 'Dólar (\$)',
      'EUR': 'Euro (€)',
    };
    final selected = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Moneda'),
        children: [
          for (final entry in options.entries)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(entry.key),
              child: _OptionRow(
                label: entry.value,
                selected: settings.currency == entry.key,
              ),
            ),
        ],
      ),
    );
    if (selected != null) {
      await settings.setCurrency(selected);
    }
  }

  Future<void> _pickTheme(
      BuildContext context, SettingsProvider settings) async {
    const options = {
      ThemeMode.system: 'Sistema',
      ThemeMode.light: 'Claro',
      ThemeMode.dark: 'Oscuro',
    };
    final selected = await showDialog<ThemeMode>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Tema'),
        children: [
          for (final entry in options.entries)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(entry.key),
              child: _OptionRow(
                label: entry.value,
                selected: settings.themeMode == entry.key,
              ),
            ),
        ],
      ),
    );
    if (selected != null) {
      await settings.setThemeMode(selected);
    }
  }

  Future<void> _pickPayDay(
      BuildContext context, SettingsProvider settings) async {
    int day = settings.payDay;
    final selected = await showDialog<int>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setState) => AlertDialog(
          title: const Text('Día de pago'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Día $day',
                  style: Theme.of(dialogContext).textTheme.titleLarge),
              Slider(
                value: day.toDouble(),
                min: 1,
                max: 31,
                divisions: 30,
                label: '$day',
                onChanged: (value) => setState(() => day = value.round()),
              ),
              const Text('Tu mes presupuestal empieza este día.'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(day),
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );
    if (selected != null) {
      await settings.setPayDay(selected);
    }
  }

  String _themeLabel(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.light:
        return 'Claro';
      case ThemeMode.dark:
        return 'Oscuro';
      case ThemeMode.system:
        return 'Sistema';
    }
  }

  Future<void> _exportBackup(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final file = await BackupService.createBackupFile();
      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path)], subject: 'Respaldo MiGasto'),
      );
    } catch (error) {
      messenger
          .showSnackBar(SnackBar(content: Text('No se pudo exportar: $error')));
    }
  }

  Future<void> _importBackup(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final files = await FilePicker.pickFiles(type: FileType.any);
    if (files.isEmpty) return;
    final path = files.first.path;
    if (path == null || !context.mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Importar respaldo'),
        content: const Text(
            'Se reemplazarán todos los datos actuales por los del archivo. ¿Continuar?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Importar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    final transactions = context.read<TransactionsProvider>();
    final accounts = context.read<AccountsProvider>();
    final categories = context.read<CategoriesProvider>();
    final settings = context.read<SettingsProvider>();
    try {
      await BackupService.restoreFromFile(path);
      await transactions.load();
      await accounts.load();
      await categories.load();
      await settings.load();
      messenger
          .showSnackBar(const SnackBar(content: Text('Respaldo restaurado')));
    } catch (error) {
      messenger
          .showSnackBar(SnackBar(content: Text('No se pudo importar: $error')));
    }
  }
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({required this.label, required this.selected});

  final String label;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(label)),
        if (selected) const AppIcon('check', size: 20),
      ],
    );
  }
}
