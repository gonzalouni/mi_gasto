import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/settings_provider.dart';
import '../../utils/formatters.dart';
import '../../widgets/app_icon.dart';
import '../models/split_models.dart';
import '../providers/split_vision_provider.dart';
import 'split_session_detail_screen.dart';

class SplitVisionHomeScreen extends StatelessWidget {
  const SplitVisionHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const AppIcon('arrowLeft'),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text('SplitVision'),
        actions: [
          IconButton(
            tooltip: 'Unirme con código',
            icon: const AppIcon('search'),
            onPressed: () => _showJoinByCodeDialog(context),
          ),
          IconButton(
            tooltip: 'Conexión al servidor',
            icon: const AppIcon('settings'),
            onPressed: () => _showServerConfigDialog(context),
          ),
        ],
      ),
      body: Consumer2<SplitVisionProvider, SettingsProvider>(
        builder: (context, splitProvider, settings, _) {
          final sessions = splitProvider.sessions;
          final currency = settings.currency;

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              _SplitOverviewCard(
                activeCount: splitProvider.activeSessionsCount,
                pendingAmount: splitProvider.totalPendingToCollect,
                currency: currency,
                hasServer: splitProvider.hasServerConfigured,
                isConnected: splitProvider.serverConnected,
                onTapServer: () => _showServerConfigDialog(context),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Cuentas compartidas',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  Text(
                    sessions.isEmpty
                        ? 'Ninguna aún'
                        : '${sessions.length} ${sessions.length == 1 ? 'cuenta' : 'cuentas'}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (sessions.isEmpty)
                _EmptySplitState(
                  onCreate: () => _showCreateSessionSheet(context),
                )
              else
                for (final session in sessions)
                  _SessionTile(
                    session: session,
                    currency: currency,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            SplitSessionDetailScreen(sessionId: session.id),
                      ),
                    ),
                    onDelete: () => splitProvider.deleteSession(session.id),
                  ),
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showCreateSessionSheet(context),
        icon: const AppIcon('add'),
        label: const Text('Nueva cuenta'),
      ),
    );
  }

  Future<void> _showServerConfigDialog(BuildContext context) async {
    final provider = context.read<SplitVisionProvider>();
    final urlCtrl = TextEditingController(text: provider.serverUrl);
    var testing = false;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Conexión con servidor'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Ingresa la URL pública de tu servidor SplitVision (Render, Railway o Ngrok) '
                'para activar el escaneo OCR de boletas y compartir cuentas entre amigos.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: urlCtrl,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'URL del servidor',
                  hintText: 'https://splitvision-api.onrender.com',
                  border: OutlineInputBorder(),
                ),
              ),
              if (testing) ...[
                const SizedBox(height: 12),
                const LinearProgressIndicator(),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: testing ? null : () => Navigator.of(dialogCtx).pop(),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: testing
                  ? null
                  : () async {
                      setDialogState(() => testing = true);
                      final ok = await provider.configureServerUrl(urlCtrl.text);
                      if (!ctx.mounted) return;
                      Navigator.of(dialogCtx).pop();
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            urlCtrl.text.trim().isEmpty
                                ? 'Modo local activado.'
                                : ok
                                    ? 'Conectado correctamente al servidor.'
                                    : 'URL guardada, pero el servidor no respondió ahora.',
                          ),
                        ),
                      );
                    },
              child: const Text('Guardar y probar'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showJoinByCodeDialog(BuildContext context) async {
    final provider = context.read<SplitVisionProvider>();
    if (!provider.hasServerConfigured) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Configura primero la URL del servidor en el ícono de ajustes para unirte a una cuenta.',
          ),
        ),
      );
      return;
    }

    final codeCtrl = TextEditingController();
    final joined = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Unirme a una cuenta'),
        content: TextField(
          controller: codeCtrl,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(
            labelText: 'Código compartido',
            hintText: 'Ej. SV-8492',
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
            child: const Text('Buscar'),
          ),
        ],
      ),
    );

    if (joined != true || codeCtrl.text.trim().isEmpty || !context.mounted) {
      return;
    }

    final session = await provider.joinSessionByCode(codeCtrl.text.trim());
    if (!context.mounted) return;
    if (session == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se encontró ninguna cuenta con ese código.'),
        ),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SplitSessionDetailScreen(sessionId: session.id),
      ),
    );
  }

  Future<void> _showCreateSessionSheet(BuildContext context) async {
    final splitProvider = context.read<SplitVisionProvider>();
    final titleCtrl = TextEditingController();
    final merchantCtrl = TextEditingController();
    final friendsCtrl = TextEditingController();
    String? pickedFilePath;
    String? pickedFileName;
    List<SplitItem> ocrItems = const [];
    var scanning = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              0,
              16,
              MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Nueva cuenta compartida',
                    style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Crea una salida con tus amigos y reparte cada consumo de forma justa.',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: titleCtrl,
                    autofocus: true,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Nombre de la salida',
                      hintText: 'Ej. Almuerzo del viernes, Parrillada...',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: merchantCtrl,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Lugar o restaurante (opcional)',
                      hintText: 'Ej. La Trattoria',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: friendsCtrl,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Amigos (separados por coma)',
                      hintText: 'Ej. Carlos, Lucía, Mateo',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: scanning
                          ? null
                          : () async {
                              final files = await FilePicker.pickFiles(
                                type: FileType.image,
                              );
                              if (files.isEmpty) return;
                              final file = files.first;
                              setSheetState(() {
                                pickedFileName = file.name;
                                pickedFilePath = file.path;
                              });

                              if (file.path != null &&
                                  splitProvider.hasServerConfigured) {
                                setSheetState(() => scanning = true);
                                final res = await splitProvider
                                    .scanReceiptWithBackend(file.path!);
                                if (!ctx.mounted) return;
                                setSheetState(() {
                                  scanning = false;
                                  if (res.isSuccess && res.items.isNotEmpty) {
                                    ocrItems = res.items;
                                    if (merchantCtrl.text.isEmpty &&
                                        res.merchant != null) {
                                      merchantCtrl.text = res.merchant!;
                                    }
                                  }
                                });
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        res.isSuccess
                                            ? 'Boleta procesada: ${res.items.length} ítems detectados.'
                                            : res.error ??
                                                'Boleta adjuntada. Puedes ingresar los ítems manualmente.',
                                      ),
                                    ),
                                  );
                                }
                              }
                            },
                      icon: const AppIcon('shoppingBag', size: 18),
                      label: Text(
                        scanning
                            ? 'Leyendo boleta...'
                            : pickedFileName != null
                                ? 'Boleta: $pickedFileName'
                                : 'Adjuntar foto de boleta (opcional)',
                      ),
                    ),
                  ),
                  if (ocrItems.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      '✓ ${ocrItems.length} platos detectados automáticamente',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.green.shade700,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: scanning
                          ? null
                          : () async {
                              final rawFriends = friendsCtrl.text
                                  .split(',')
                                  .map((s) => s.trim())
                                  .where((s) => s.isNotEmpty)
                                  .toList();

                              final created = await splitProvider.createSession(
                                title: titleCtrl.text.trim().isNotEmpty
                                    ? titleCtrl.text.trim()
                                    : 'Cuenta compartida',
                                merchant: merchantCtrl.text.trim(),
                                tipPercent: 10.0,
                                friendNames: rawFriends,
                                initialItems: ocrItems,
                                receiptPath: pickedFilePath,
                              );

                              if (!context.mounted) return;
                              Navigator.of(sheetCtx).pop();
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => SplitSessionDetailScreen(
                                    sessionId: created.id,
                                  ),
                                ),
                              );
                            },
                      icon: const AppIcon('add'),
                      label: const Text('Crear cuenta'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SplitOverviewCard extends StatelessWidget {
  const _SplitOverviewCard({
    required this.activeCount,
    required this.pendingAmount,
    required this.currency,
    required this.hasServer,
    required this.isConnected,
    required this.onTapServer,
  });

  final int activeCount;
  final double pendingAmount;
  final String currency;
  final bool hasServer;
  final bool isConnected;
  final VoidCallback onTapServer;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Pendiente por cobrar ($activeCount)',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                InkWell(
                  onTap: onTapServer,
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: scheme.surface.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      isConnected
                          ? '● En línea'
                          : hasServer
                              ? '○ Sin conexión'
                              : '○ Modo local',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: isConnected ? Colors.green.shade700 : null,
                          ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              formatMoney(pendingAmount, currency),
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: scheme.onPrimaryContainer,
                  ),
            ),
            const SizedBox(height: 6),
            Text(
              'Divide cuentas entre amigos y registra tu parte directo en MiGasto.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _SessionTile extends StatelessWidget {
  const _SessionTile({
    required this.session,
    required this.currency,
    required this.onTap,
    required this.onDelete,
  });

  final SplitSession session;
  final String currency;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final statusLabel = session.isConfirmed ? 'Cerrada' : 'Abierta';

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: scheme.primaryContainer,
          child: AppIcon(
            session.isConfirmed ? 'checklist' : 'foodTray',
            size: 20,
            color: scheme.onPrimaryContainer,
          ),
        ),
        title: Text(
          session.title,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text(
          '${session.merchant.isNotEmpty ? '${session.merchant} · ' : ''}'
          '${session.paidCount}/${session.participants.length} pagados · $statusLabel',
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              formatMoney(session.total, currency),
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            IconButton(
              icon: const AppIcon('trash', size: 18),
              onPressed: onDelete,
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptySplitState extends StatelessWidget {
  const _EmptySplitState({required this.onCreate});

  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 16),
      child: Column(
        children: [
          AppIcon(
            'foodTray',
            size: 48,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(height: 12),
          Text(
            'Aún no tienes cuentas compartidas',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Crea tu primera salida con amigos, agrega los consumos o escanea una boleta y divide la cuenta en segundos.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          FilledButton.tonalIcon(
            onPressed: onCreate,
            icon: const AppIcon('add', size: 18),
            label: const Text('Crear mi primera cuenta'),
          ),
        ],
      ),
    );
  }
}
