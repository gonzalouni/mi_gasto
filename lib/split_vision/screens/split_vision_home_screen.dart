import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../providers/settings_provider.dart';
import '../../utils/formatters.dart';
import '../../widgets/app_icon.dart';
import '../models/split_models.dart';
import '../providers/split_vision_provider.dart';
import '../utils/hamilton_splitter.dart';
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
        title: const Text('SplitVision · Dividir Cuenta'),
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
                ocrEnabled: splitProvider.ocrAutoEnabled,
                onToggleOcr: splitProvider.toggleOcrFeatureFlag,
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Mesas y boletas grupales',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  Text(
                    '${sessions.length} registradas',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (sessions.isEmpty)
                const _EmptySplitState()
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
                    onDelete: () =>
                        splitProvider.deleteSession(session.id),
                  ),
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showCreateSessionSheet(context),
        icon: const AppIcon('add'),
        label: const Text('Nueva mesa'),
      ),
    );
  }

  Future<void> _showCreateSessionSheet(BuildContext context) async {
    final splitProvider = context.read<SplitVisionProvider>();
    final titleCtrl = TextEditingController();
    final merchantCtrl = TextEditingController();
    final friendsCtrl = TextEditingController(text: 'Andrés, Valeria');
    var selectedPresetIndex = 0;
    var useOcrPreset = splitProvider.ocrAutoEnabled;
    String? pickedFileName;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final presets = SplitOcrPresets.templates;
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
                    'Nueva mesa en SplitVision',
                    style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    splitProvider.ocrAutoEnabled
                        ? 'Modo OCR Automático activo: escanea una boleta o usa una plantilla extraída.'
                        : 'Contingencia activa (Late Binding): Modo de ingreso manual directo.',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 14),
                  if (splitProvider.ocrAutoEnabled) ...[
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Extraer platos con OCR de boleta'),
                      subtitle: Text(
                        pickedFileName != null
                            ? 'Archivo cargado: $pickedFileName'
                            : 'Carga una imagen o selecciona una boleta',
                      ),
                      value: useOcrPreset,
                      onChanged: (v) => setSheetState(() => useOcrPreset = v),
                    ),
                    if (useOcrPreset) ...[
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () async {
                                final files = await FilePicker.pickFiles(
                                  type: FileType.image,
                                );
                                if (files.isNotEmpty) {
                                  final file = files.first;
                                  setSheetState(() {
                                    pickedFileName = file.name;
                                    if (titleCtrl.text.isEmpty) {
                                      titleCtrl.text = 'Boleta escaneada';
                                    }
                                  });
                                }
                              },
                              icon: const AppIcon('shoppingBag', size: 18),
                              label: Text(
                                pickedFileName ?? 'Subir foto de boleta',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<int>(
                        initialValue: selectedPresetIndex,
                        decoration: const InputDecoration(
                          labelText: 'Boleta detectada por OCR',
                          border: OutlineInputBorder(),
                        ),
                        items: List.generate(presets.length, (i) {
                          final p = presets[i];
                          return DropdownMenuItem(
                            value: i,
                            child: Text('${p['title']} (${p['merchant']})'),
                          );
                        }),
                        onChanged: (v) {
                          if (v != null) {
                            setSheetState(() {
                              selectedPresetIndex = v;
                              titleCtrl.text =
                                  presets[v]['title'] as String;
                              merchantCtrl.text =
                                  presets[v]['merchant'] as String;
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 12),
                    ],
                  ],
                  TextField(
                    controller: titleCtrl,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Nombre de la salida / evento',
                      hintText: 'Ej. Almuerzo de viernes',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: merchantCtrl,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Restaurante o local',
                      hintText: 'Ej. La Trattoria',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: friendsCtrl,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Amigos en la mesa (separados por coma)',
                      hintText: 'Ej. Andrés, Valeria, Diego',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () async {
                        final presetsList = SplitOcrPresets.templates;
                        final preset = presetsList[selectedPresetIndex];
                        final rawFriends = friendsCtrl.text
                            .split(',')
                            .map((s) => s.trim())
                            .where((s) => s.isNotEmpty)
                            .toList();

                        final items = <SplitItem>[];
                        if (useOcrPreset && splitProvider.ocrAutoEnabled) {
                          const uuid = Uuid();
                          for (final raw
                              in preset['items'] as List<dynamic>) {
                            final m = raw as Map<String, dynamic>;
                            items.add(
                              SplitItem(
                                id: uuid.v4(),
                                name: m['name'] as String,
                                quantity: m['qty'] as int,
                                unitPrice: (m['price'] as num).toDouble(),
                                assignedParticipantIds: const [],
                              ),
                            );
                          }
                        }

                        final title = titleCtrl.text.trim().isNotEmpty
                            ? titleCtrl.text.trim()
                            : (useOcrPreset
                                ? preset['title'] as String
                                : 'Mesa grupal');
                        final merchant = merchantCtrl.text.trim().isNotEmpty
                            ? merchantCtrl.text.trim()
                            : (useOcrPreset
                                ? preset['merchant'] as String
                                : '');

                        final created = await splitProvider.createSession(
                          title: title,
                          merchant: merchant,
                          tipPercent: 10.0,
                          friendNames: rawFriends,
                          initialItems: items,
                          receiptPath: pickedFileName,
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
                      label: const Text('Crear mesa y repartir'),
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
    required this.ocrEnabled,
    required this.onToggleOcr,
  });

  final int activeCount;
  final double pendingAmount;
  final String currency;
  final bool ocrEnabled;
  final ValueChanged<bool> onToggleOcr;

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
            Text(
              'Por cobrar en mesas activas ($activeCount)',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 4),
            Text(
              formatMoney(pendingAmount, currency),
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: scheme.onPrimaryContainer,
                  ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Reparto exacto al centavo con algoritmo de Hamilton y control de estados FSM.',
            ),
            const Divider(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    ocrEnabled
                        ? 'Feature Flag: OCR Automático Activo'
                        : 'Feature Flag: Modo Manual (Contingencia)',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                ),
                Switch(
                  value: ocrEnabled,
                  onChanged: onToggleOcr,
                ),
              ],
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
          '${session.paidCount}/${session.participants.length} pagados · '
          '${session.state.code}',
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
  const _EmptySplitState();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(
        children: [
          AppIcon(
            'foodTray',
            size: 48,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(height: 12),
          Text(
            'Sin cuentas grupales activas',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          const Text(
            'Pulsa "Nueva mesa" para escanear una boleta y dividir la cuenta con tus amigos.',
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
