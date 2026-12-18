import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/settings_provider.dart';
import '../../utils/formatters.dart';
import '../../widgets/app_icon.dart';
import '../models/split_models.dart';
import '../providers/split_vision_provider.dart';
import '../services/split_api_client.dart';
import 'split_auth_screen.dart';
import 'split_session_detail_screen.dart';

class SplitVisionHomeScreen extends StatelessWidget {
  const SplitVisionHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer2<SplitVisionProvider, SettingsProvider>(
      builder: (context, splitProvider, settings, _) {
        if (!splitProvider.isAuthenticated) {
          return SplitAuthScreen(
            onConfigureServer: () => _showServerConfigDialog(context),
          );
        }

        final sessions = splitProvider.sessions;
        final currency = settings.currency;
        final invitations = splitProvider.invitations;

        return Scaffold(
          appBar: AppBar(
            leading: IconButton(
              icon: const AppIcon('arrowLeft'),
              onPressed: () => Navigator.of(context).pop(),
            ),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('SplitVision'),
                if (splitProvider.currentUsername != null)
                  Text(
                    '@${splitProvider.currentUsername}',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Mi número Yape / Plin',
                icon: const AppIcon('wallet'),
                onPressed: () => _showWalletProfileDialog(context),
              ),
              IconButton(
                tooltip: 'Unirme con código',
                icon: const AppIcon('userAdd'),
                onPressed: () => _showJoinByCodeDialog(context),
              ),
              IconButton(
                tooltip: 'Actualizar grupos',
                icon: splitProvider.loadingCloud
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const AppIcon('refresh'),
                onPressed: splitProvider.loadingCloud
                    ? null
                    : () => splitProvider.refreshCloudGroups(),
              ),
              IconButton(
                tooltip: 'Conexión al servidor',
                icon: const AppIcon('settings'),
                onPressed: () => _showServerConfigDialog(context),
              ),
              IconButton(
                tooltip: 'Cerrar sesión',
                icon: const AppIcon('logout'),
                onPressed: () async {
                  await splitProvider.logout();
                  if (!context.mounted) return;
                  Navigator.of(context).popUntil((route) => route.isFirst);
                },
              ),
            ],
          ),
          body: RefreshIndicator(
            onRefresh: () => splitProvider.refreshCloudGroups(),
            child: ListView(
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
                if (invitations.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  _PendingInvitationsSection(
                    invitations: invitations,
                    onRespond: (inv, accept) async {
                      final ok = await splitProvider.respondInvitation(
                        invitationId: inv.invitationId,
                        accept: accept,
                      );
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            ok
                                ? (accept
                                    ? 'Te uniste al grupo "${inv.eventName}".'
                                    : 'Invitación rechazada.')
                                : 'No se pudo procesar la invitación.',
                          ),
                        ),
                      );
                    },
                  ),
                ],
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Grupos y cuentas',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    Text(
                      sessions.isEmpty
                          ? 'Ninguno aún'
                          : '${sessions.length} ${sessions.length == 1 ? 'grupo' : 'grupos'}',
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
                      onDelete: () async {
                        final error =
                            await splitProvider.deleteSession(session.id);
                        if (!context.mounted) return;
                        if (error != null) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(error)),
                          );
                        }
                      },
                    ),
              ],
            ),
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _showCreateSessionSheet(context),
            icon: const AppIcon('add'),
            label: const Text('Nuevo grupo'),
          ),
        );
      },
    );
  }

  Future<void> _showWalletProfileDialog(BuildContext context) async {
    final provider = context.read<SplitVisionProvider>();
    final phoneCtrl = TextEditingController(text: provider.walletPhone);
    var saving = false;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Mi número Yape / Plin'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Guarda tu número para que tus amigos lo tengan listo al pagarte.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Número de celular',
                  hintText: '999 888 777',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.of(dialogCtx).pop(),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      setDialogState(() => saving = true);
                      await provider.setWalletPhone(phoneCtrl.text.trim());
                      if (!dialogCtx.mounted) return;
                      Navigator.of(dialogCtx).pop();
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Número Yape / Plin guardado.'),
                        ),
                      );
                    },
              child: saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Guardar'),
            ),
          ],
        ),
      ),
    );
    phoneCtrl.dispose();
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
                'Ingresa la URL de tu servidor SplitVision (local en PC o en la nube) '
                'para activar el escaneo OCR de boletas y compartir cuentas entre amigos.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: urlCtrl,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'URL del servidor',
                  hintText: 'http://10.0.2.2:3000',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ActionChip(
                    label: const Text('Nube (Railway)'),
                    onPressed: testing
                        ? null
                        : () => urlCtrl.text =
                            'https://app-production-2c8396a1.up.railway.app',
                  ),
                  ActionChip(
                    label: const Text('Emulador local (10.0.2.2:3000)'),
                    onPressed: testing
                        ? null
                        : () => urlCtrl.text = 'http://10.0.2.2:3000',
                  ),
                ],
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
    final codeCtrl = TextEditingController();
    var joining = false;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Unirme a un grupo'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Ingresa el código de 6 letras que te compartieron por WhatsApp.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: codeCtrl,
                autofocus: true,
                enabled: !joining,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Código del grupo',
                  hintText: 'Ej. K8P4M2',
                  border: OutlineInputBorder(),
                ),
              ),
              if (joining) ...[
                const SizedBox(height: 12),
                const LinearProgressIndicator(),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: joining ? null : () => Navigator.of(dialogCtx).pop(),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: joining
                  ? null
                  : () async {
                      final code = codeCtrl.text.trim();
                      if (code.length < 4) return;
                      setDialogState(() => joining = true);
                      final res = await provider.joinGroupByCode(code);
                      if (!ctx.mounted) return;
                      setDialogState(() => joining = false);
                      Navigator.of(dialogCtx).pop();
                      if (!context.mounted) return;
                      if (res.error != null || res.session == null) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              res.error ?? 'No se encontró ese código.',
                            ),
                          ),
                        );
                        return;
                      }
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => SplitSessionDetailScreen(
                            sessionId: res.session!.id,
                          ),
                        ),
                      );
                    },
              child: const Text('Unirme'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showCreateSessionSheet(BuildContext context) async {
    final splitProvider = context.read<SplitVisionProvider>();
    final titleCtrl = TextEditingController();
    final merchantCtrl = TextEditingController();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetCtx) => Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          MediaQuery.of(sheetCtx).viewInsets.bottom + 24,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Nueva cuenta compartida',
                style: Theme.of(sheetCtx).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                'Crea una salida o gasto grupal; luego podrás escanear boletas y agregar participantes.',
                style: Theme.of(sheetCtx).textTheme.bodySmall,
              ),
              const SizedBox(height: 14),
              TextField(
                controller: titleCtrl,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Nombre de la salida',
                  hintText: 'Ej. Viaje de fin de semana, Compras, Salida...',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: merchantCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Lugar (opcional)',
                  hintText: 'Ej. Supermercado, Cine, Restaurante...',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () async {
                    final created = await splitProvider.createSession(
                      title: titleCtrl.text.trim().isNotEmpty
                          ? titleCtrl.text.trim()
                          : 'Cuenta compartida',
                      merchant: merchantCtrl.text.trim(),
                      tipPercent: 0.0,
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
      ),
    );
  }
}

class _PendingInvitationsSection extends StatelessWidget {
  const _PendingInvitationsSection({
    required this.invitations,
    required this.onRespond,
  });

  final List<CloudInvitation> invitations;
  final Future<void> Function(CloudInvitation inv, bool accept) onRespond;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: scheme.secondary.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppIcon(
                'envelope',
                size: 18,
                color: scheme.secondary,
              ),
              const SizedBox(width: 8),
              Text(
                'Invitaciones pendientes (${invitations.length})',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final inv in invitations)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: scheme.surface,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            inv.eventName,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            'Invitado por @${inv.inviter}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: () => onRespond(inv, false),
                      child: const Text('Ignorar'),
                    ),
                    const SizedBox(width: 4),
                    FilledButton(
                      onPressed: () => onRespond(inv, true),
                      child: const Text('Unirme'),
                    ),
                  ],
                ),
              ),
            ),
        ],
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
