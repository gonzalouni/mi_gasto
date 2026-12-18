import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../utils/formatters.dart';
import '../../widgets/app_icon.dart';
import '../models/split_models.dart';
import '../providers/split_vision_provider.dart';
import '../services/split_api_client.dart';

Future<void> showSmartPaymentSheet({
  required BuildContext context,
  required SplitSession session,
  required SplitParticipant participant,
  required String participantLabel,
  required double shareAmount,
  required String currency,
  SplitParticipant? collector,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => _SmartPaymentSheet(
      session: session,
      participant: participant,
      participantLabel: participantLabel,
      shareAmount: shareAmount,
      currency: currency,
      collector: collector,
    ),
  );
}

class _SmartPaymentSheet extends StatefulWidget {
  const _SmartPaymentSheet({
    required this.session,
    required this.participant,
    required this.participantLabel,
    required this.shareAmount,
    required this.currency,
    this.collector,
  });

  final SplitSession session;
  final SplitParticipant participant;
  final String participantLabel;
  final double shareAmount;
  final String currency;
  final SplitParticipant? collector;

  @override
  State<_SmartPaymentSheet> createState() => _SmartPaymentSheetState();
}

class _SmartPaymentSheetState extends State<_SmartPaymentSheet> {
  static const _appLauncher = MethodChannel('com.example.mi_gasto/app_launcher');
  late String _selectedMethod;
  late bool _isPaid;
  late final TextEditingController _voucherCtrl;
  late final TextEditingController _phoneCtrl;

  bool _scanningVoucher = false;
  bool _saving = false;
  VoucherOcrResult? _ocrResult;

  @override
  void initState() {
    super.initState();
    _selectedMethod = widget.participant.paymentMethod;
    _isPaid = widget.participant.isPaid;
    _voucherCtrl = TextEditingController(text: widget.participant.voucherRef);
    final collectorPhone = widget.collector?.phone?.trim() ?? '';
    final savedPhone = collectorPhone.isNotEmpty
        ? collectorPhone
        : context.read<SplitVisionProvider>().walletPhone;
    _phoneCtrl = TextEditingController(text: savedPhone);
  }

  @override
  void dispose() {
    _voucherCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  bool get _isDigitalWallet =>
      _selectedMethod == 'YAPE' || _selectedMethod == 'PLIN';

  Future<void> _copyText(String text, String label) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label copiado: $text')),
    );
  }

  Future<void> _launchWalletApp() async {
    final amountText = widget.shareAmount.toStringAsFixed(2);
    final phone = _phoneCtrl.text.trim();
    final isYape = _selectedMethod == 'YAPE';
    final appLabel = isYape ? 'Yape' : 'Plin';
    final packageName = isYape
        ? 'com.bcp.innovacxion.yapeapp'
        : 'pe.com.interbank.mobilebanking';

    final collector = widget.collector;
    if (isYape &&
        collector != null &&
        collector.hasQr &&
        collector.userId != null &&
        collector.userId!.isNotEmpty) {
      final provider = context.read<SplitVisionProvider>();
      final qrBytes = await provider.fetchUserQrBytes(collector.userId!);
      if (qrBytes != null && qrBytes.isNotEmpty) {
        try {
          final tempDir = await getTemporaryDirectory();
          final file = File('${tempDir.path}/yape_qr_${collector.userId}.png');
          await file.writeAsBytes(qrBytes, flush: true);
          await Clipboard.setData(ClipboardData(text: amountText));
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'Monto $amountText copiado. Abriendo Yape directo con el QR de ${collector.cleanName}...',
                ),
              ),
            );
          }
          final shared = await _appLauncher.invokeMethod<bool>(
            'shareImageToPackage',
            {'package': packageName, 'path': file.path},
          );
          if (shared == true) return;
        } catch (_) {}
      }
    }

    if (phone.isNotEmpty) {
      await Clipboard.setData(ClipboardData(text: phone));
    } else {
      await Clipboard.setData(ClipboardData(text: amountText));
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            phone.isNotEmpty
                ? 'Número $phone copiado, listo para pegar en $appLabel (Monto: ${formatMoney(widget.shareAmount, widget.currency)})'
                : 'Monto $amountText copiado, listo para pegar en $appLabel.',
          ),
        ),
      );
    }

    var opened = false;
    try {
      final launched = await _appLauncher.invokeMethod<bool>(
        'launchPackage',
        {'package': packageName},
      );
      opened = launched == true;
    } catch (_) {
      opened = false;
    }

    if (!opened) {
      final primaryUri = Uri.parse(isYape ? 'yape://' : 'plin://');
      try {
        opened = await launchUrl(
          primaryUri,
          mode: LaunchMode.externalApplication,
        );
      } catch (_) {
        opened = false;
      }
    }

    if (!opened) {
      final storeUri = Uri.parse(
        'https://play.google.com/store/apps/details?id=$packageName',
      );
      try {
        await launchUrl(storeUri, mode: LaunchMode.externalApplication);
      } catch (_) {}
    }
  }

  Future<void> _scanVoucher() async {
    final provider = context.read<SplitVisionProvider>();
    if (!provider.hasServerConfigured) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Configura primero la URL del servidor para verificar capturas con OCR.',
          ),
        ),
      );
      return;
    }

    final files = await FilePicker.pickFiles(type: FileType.image);
    if (files.isEmpty) return;
    final filePath = files.first.path;
    if (filePath == null || !mounted) return;

    setState(() {
      _scanningVoucher = true;
      _ocrResult = null;
    });

    final result = await provider.scanPaymentVoucher(
      filePath,
      expectedAmount: widget.shareAmount,
    );

    if (!mounted) return;
    setState(() {
      _scanningVoucher = false;
      _ocrResult = result;
      if (result.isSuccess && !result.isDuplicate) {
        if (result.wallet == 'YAPE' ||
            result.wallet == 'PLIN' ||
            result.wallet == 'TRANSFERENCIA') {
          _selectedMethod = result.wallet;
        }
        if (result.operationCode != null &&
            result.operationCode!.trim().isNotEmpty) {
          _voucherCtrl.text = result.verified
              ? '${result.operationCode!} [OCR✓]'
              : result.operationCode!;
        }
        if (result.verified) {
          _isPaid = true;
        }
      }
    });
  }

  Future<void> _savePayment() async {
    if (_ocrResult?.isDuplicate == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _ocrResult!.duplicateReason ??
                'Este comprobante ya fue usado anteriormente.',
          ),
        ),
      );
      return;
    }

    setState(() => _saving = true);
    final provider = context.read<SplitVisionProvider>();

    if (_isPaid &&
        _ocrResult != null &&
        _ocrResult!.isSuccess &&
        !_ocrResult!.isDuplicate &&
        (_ocrResult!.operationCode != null || _ocrResult!.imageHash != null)) {
      final regErr = await provider.registerVerifiedVoucher(
        operationCode: _ocrResult!.operationCode ?? _voucherCtrl.text.trim(),
        wallet: _selectedMethod,
        amount: _ocrResult!.amount ?? widget.shareAmount,
        sessionId: widget.session.id,
        imageHash: _ocrResult!.imageHash,
      );
      if (regErr != null && mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(regErr)),
        );
        return;
      }
    }

    final error = await provider.markParticipantPayment(
      sessionId: widget.session.id,
      participantId: widget.participant.id,
      paymentMethod: _selectedMethod,
      voucherRef: _voucherCtrl.text,
      isPaid: _isPaid,
    );

    if (!mounted) return;
    setState(() => _saving = false);

    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error)),
      );
      return;
    }

    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _isPaid
              ? 'Pago de ${widget.participantLabel} registrado.'
              : 'Estado de pago actualizado.',
        ),
      ),
    );
  }

  void _sharePaymentReminder(String myWalletPhone) {
    final appLabel = _selectedMethod == 'YAPE' ? 'Yape' : 'Plin';
    final amountFormatted = formatMoney(widget.shareAmount, widget.currency);
    final phonePart = myWalletPhone.trim().isNotEmpty
        ? ' a mi $appLabel *${myWalletPhone.trim()}*'
        : ' por $appLabel';
    final text =
        'Hola ${widget.participant.cleanName} 👋, te paso el resumen de *${widget.session.title}*: '
        'tu parte es *$amountFormatted*$phonePart.';
    SharePlus.instance.share(
      ShareParams(
        text: text,
        subject: 'Cobro · ${widget.session.title}',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final provider = context.watch<SplitVisionProvider>();
    final isPayerMe =
        widget.participant.isCurrentUser(provider.currentUsername);
    final rule = SplitPaymentRule.of(_selectedMethod);
    final isYape = _selectedMethod == 'YAPE';
    final walletColor = isYape
        ? const Color(0xFF742384)
        : const Color(0xFF00A89D);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isPayerMe
                            ? 'Pagar mi parte'
                            : 'Cobro a ${widget.participant.cleanName}',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        isPayerMe && widget.collector != null
                            ? 'Para ${widget.collector!.cleanName} · ${widget.session.title}'
                            : widget.session.title,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    formatMoney(widget.shareAmount, widget.currency),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Selector rápido de método
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: SplitPaymentRule.table.values.map((r) {
                final selected = r.method == _selectedMethod;
                return ChoiceChip(
                  label: Text(r.label),
                  selected: selected,
                  onSelected: _saving
                      ? null
                      : (_) => setState(() => _selectedMethod = r.method),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),

            // Bloque 1: Pago P2P en 1 toque (solo si YO soy quien debe pagar)
            if (_isDigitalWallet && isPayerMe) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: walletColor.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: walletColor.withValues(alpha: 0.25),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        AppIcon(
                          'bolt',
                          size: 18,
                          color: walletColor,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Pago rápido con ${isYape ? 'Yape' : 'Plin'} (0% comisión)',
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: walletColor,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _phoneCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: InputDecoration(
                        labelText: 'Número ${isYape ? 'Yape' : 'Plin'} del cobrador',
                        hintText: 'Ej. 987654321',
                        isDense: true,
                        filled: true,
                        fillColor: scheme.surface,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        suffixIcon: IconButton(
                          tooltip: 'Copiar número',
                          icon: const AppIcon('copy', size: 18),
                          onPressed: () {
                            final phone = _phoneCtrl.text.trim();
                            if (phone.isNotEmpty) {
                              _copyText(phone, 'Número');
                            }
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _copyText(
                              widget.shareAmount.toStringAsFixed(2),
                              'Monto',
                            ),
                            icon: const AppIcon('copy', size: 16),
                            label: Text(
                              'Copiar ${widget.shareAmount.toStringAsFixed(2)}',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _launchWalletApp,
                            style: FilledButton.styleFrom(
                              backgroundColor: walletColor,
                              foregroundColor: Colors.white,
                            ),
                            icon: const AppIcon('squareArrowRightUp', size: 16),
                            label: Text('Abrir ${isYape ? 'Yape' : 'Plin'}'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],

            if (_isDigitalWallet && !isPayerMe) ...[
              OutlinedButton.icon(
                onPressed: _saving
                    ? null
                    : () => _sharePaymentReminder(provider.walletPhone),
                icon: AppIcon('upload', size: 18, color: walletColor),
                label: Text(
                  'Enviar recordatorio de ${isYape ? 'Yape' : 'Plin'} a ${widget.participant.cleanName}',
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: walletColor,
                  side: BorderSide(color: walletColor.withValues(alpha: 0.4)),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],

            // Bloque 2: Verificación automática por OCR de captura
            OutlinedButton.icon(
              onPressed: (_scanningVoucher || _saving) ? null : _scanVoucher,
              icon: _scanningVoucher
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const AppIcon('scan', size: 18),
              label: Text(
                _scanningVoucher
                    ? 'Verificando captura con OCR...'
                    : isPayerMe
                        ? 'Subir mi captura de pago (Verificación OCR)'
                        : 'Verificar captura recibida (OCR)',
              ),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),

            if (_ocrResult != null) ...[
              const SizedBox(height: 10),
              _VoucherOcrStatusCard(
                result: _ocrResult!,
                expectedAmount: widget.shareAmount,
                currency: widget.currency,
              ),
            ],

            const SizedBox(height: 12),
            TextField(
              controller: _voucherCtrl,
              decoration: InputDecoration(
                labelText: rule.requiresEvidence
                    ? 'Código de operación / Voucher *'
                    : 'Nota opcional',
                hintText: rule.requiresEvidence
                    ? 'Ej. 01234567'
                    : 'Pagado en el momento',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(height: 4),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Marcar como pagado'),
              value: _isPaid,
              onChanged: _saving
                  ? null
                  : (v) => setState(() => _isPaid = v),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed:
                  (_saving || _ocrResult?.isDuplicate == true) ? null : _savePayment,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const AppIcon('checkCircle', size: 20),
              label: Text(
                isPayerMe ? 'Guardar mi pago' : 'Confirmar cobro',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VoucherOcrStatusCard extends StatelessWidget {
  const _VoucherOcrStatusCard({
    required this.result,
    required this.expectedAmount,
    required this.currency,
  });

  final VoucherOcrResult result;
  final double expectedAmount;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    if (!result.isSuccess) {
      return _BannerBox(
        color: scheme.errorContainer.withValues(alpha: 0.65),
        iconColor: scheme.error,
        icon: 'alertCircle',
        title: 'No se pudo leer la captura',
        subtitle: result.error ?? 'Puedes ingresar el código manualmente.',
      );
    }

    if (result.isDuplicate) {
      return _BannerBox(
        color: scheme.errorContainer.withValues(alpha: 0.75),
        iconColor: scheme.error,
        icon: 'shieldX',
        title: 'Comprobante duplicado detectado',
        subtitle: result.duplicateReason ??
            'Esta captura o código de operación ya fue registrado antes.',
      );
    }

    final amountMismatch = result.amount != null && !result.amountMatches;
    if (amountMismatch) {
      return _BannerBox(
        color: Colors.amber.withValues(alpha: 0.18),
        iconColor: Colors.amber.shade900,
        icon: 'alertTriangle',
        title: 'Monto diferente al esperado',
        subtitle:
            'OCR leyó ${formatMoney(result.amount!, currency)} (${result.wallet}), '
            'pero la deuda es ${formatMoney(expectedAmount, currency)}'
            '${result.operationCode != null ? ' · Op: ${result.operationCode}' : ''}.',
      );
    }

    if (result.verified) {
      return _BannerBox(
        color: Colors.green.withValues(alpha: 0.14),
        iconColor: Colors.green.shade800,
        icon: 'verified',
        title: 'Verificado por OCR · ${result.wallet}',
        subtitle: [
          if (result.amount != null) formatMoney(result.amount!, currency),
          if (result.operationCode != null) 'Op: ${result.operationCode}',
          if (result.dateText != null) result.dateText!,
        ].join(' · '),
      );
    }

    return _BannerBox(
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
      iconColor: scheme.onSurfaceVariant,
      icon: 'infoCircle',
      title: 'Captura leída parcialmente',
      subtitle:
          'No se encontró código de operación claro. Verifica los datos antes de guardar.',
    );
  }
}

class _BannerBox extends StatelessWidget {
  const _BannerBox({
    required this.color,
    required this.iconColor,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final Color color;
  final Color iconColor;
  final String icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppIcon(icon, color: iconColor, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: iconColor,
                  ),
                ),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(subtitle, style: theme.textTheme.bodySmall),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
