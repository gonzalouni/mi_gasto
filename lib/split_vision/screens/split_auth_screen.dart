import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../widgets/app_icon.dart';
import '../providers/split_vision_provider.dart';

/// Pantalla moderna de autenticación general para MiGasto:
/// - Iniciar sesión: DNI (8 dígitos) + Contraseña
/// - Registro: DNI + Teléfono + Nombre/Usuario + Contraseña
class SplitAuthScreen extends StatefulWidget {
  const SplitAuthScreen({
    super.key,
    this.onConfigureServer,
    this.showBackButton = false,
  });

  final VoidCallback? onConfigureServer;
  final bool showBackButton;

  @override
  State<SplitAuthScreen> createState() => _SplitAuthScreenState();
}

class _SplitAuthScreenState extends State<SplitAuthScreen> {
  bool _isRegister = false;
  bool _obscurePassword = true;
  bool _submitting = false;
  String? _errorText;

  final _dniCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _usernameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();

  @override
  void dispose() {
    _dniCtrl.dispose();
    _phoneCtrl.dispose();
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final dni = _dniCtrl.text.trim();
    final phone = _phoneCtrl.text.trim();
    final username = _usernameCtrl.text.trim();
    final password = _passwordCtrl.text;

    if (!RegExp(r'^\d{8}$').hasMatch(dni)) {
      setState(() => _errorText = 'Ingresa un DNI válido de 8 dígitos.');
      return;
    }

    if (_isRegister) {
      if (phone.length < 7) {
        setState(
          () => _errorText = 'Ingresa un número de teléfono válido.',
        );
        return;
      }
      if (username.length < 3) {
        setState(
          () => _errorText =
              'Tu nombre o usuario debe tener al menos 3 caracteres.',
        );
        return;
      }
    }

    if (password.length < 6) {
      setState(
        () => _errorText = 'La contraseña debe tener al menos 6 caracteres.',
      );
      return;
    }

    setState(() {
      _submitting = true;
      _errorText = null;
    });

    final provider = context.read<SplitVisionProvider>();
    final String? err;
    if (_isRegister) {
      err = await provider.registerAccount(
        dni: dni,
        phone: phone,
        username: username,
        password: password,
      );
    } else {
      err = await provider.loginWithDni(
        dni: dni,
        password: password,
      );
    }

    if (!mounted) return;
    setState(() {
      _submitting = false;
      _errorText = err;
    });
  }

  Future<void> _openServerDialog() async {
    if (widget.onConfigureServer != null) {
      widget.onConfigureServer!();
      return;
    }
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
              TextField(
                controller: urlCtrl,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'URL del servidor',
                  hintText: SplitVisionProvider.defaultCloudUrl,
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
                        : () =>
                            urlCtrl.text = SplitVisionProvider.defaultCloudUrl,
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
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            ok
                                ? 'Conectado al servidor correctamente.'
                                : 'No se pudo conectar al servidor.',
                          ),
                        ),
                      );
                    },
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final provider = context.watch<SplitVisionProvider>();

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        automaticallyImplyLeading: false,
        leading: widget.showBackButton
            ? IconButton(
                icon: const AppIcon('arrowLeft'),
                onPressed: () => Navigator.of(context).pop(),
              )
            : null,
        actions: [
          IconButton(
            tooltip: 'Configurar servidor',
            icon: const AppIcon('settings'),
            onPressed: _openServerDialog,
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Cabecera visual moderna
                  Center(
                    child: Container(
                      width: 68,
                      height: 68,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            scheme.primary,
                            scheme.tertiary,
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(22),
                        boxShadow: [
                          BoxShadow(
                            color: scheme.primary.withValues(alpha: 0.28),
                            blurRadius: 18,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.account_balance_wallet_rounded,
                        color: Colors.white,
                        size: 34,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'MiGasto',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _isRegister
                        ? 'Crea tu cuenta para gestionar tus finanzas y dividir gastos con tu grupo.'
                        : 'Inicia sesión con tu DNI para acceder a tus finanzas y grupos.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Selector moderno Iniciar sesión / Registrarse
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest.withValues(
                        alpha: 0.65,
                      ),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _ModeTab(
                            label: 'Iniciar sesión',
                            selected: !_isRegister,
                            onTap: _submitting
                                ? null
                                : () => setState(() {
                                      _isRegister = false;
                                      _errorText = null;
                                    }),
                          ),
                        ),
                        Expanded(
                          child: _ModeTab(
                            label: 'Crear cuenta',
                            selected: _isRegister,
                            onTap: _submitting
                                ? null
                                : () => setState(() {
                                      _isRegister = true;
                                      _errorText = null;
                                    }),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Tarjeta del formulario
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: scheme.surface,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: scheme.outlineVariant.withValues(alpha: 0.7),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.04),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // DNI (siempre)
                        TextField(
                          controller: _dniCtrl,
                          enabled: !_submitting,
                          keyboardType: TextInputType.number,
                          maxLength: 8,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          decoration: InputDecoration(
                            labelText: 'DNI',
                            hintText: '8 dígitos',
                            counterText: '',
                            prefixIcon: const Icon(Icons.badge_outlined),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),

                        // Campos extra solo en Registro
                        if (_isRegister) ...[
                          const SizedBox(height: 14),
                          TextField(
                            controller: _phoneCtrl,
                            enabled: !_submitting,
                            keyboardType: TextInputType.phone,
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(
                                RegExp(r'[\d+\s]'),
                              ),
                            ],
                            decoration: InputDecoration(
                              labelText: 'Número de teléfono',
                              hintText: 'Ej. 987654321',
                              prefixIcon: const Icon(Icons.phone_outlined),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: _usernameCtrl,
                            enabled: !_submitting,
                            textCapitalization: TextCapitalization.none,
                            decoration: InputDecoration(
                              labelText: 'Nombre o usuario',
                              hintText: 'Ej. gonzalo',
                              prefixIcon:
                                  const Icon(Icons.person_outline_rounded),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                          ),
                        ],

                        const SizedBox(height: 14),
                        TextField(
                          controller: _passwordCtrl,
                          enabled: !_submitting,
                          obscureText: _obscurePassword,
                          onSubmitted: (_) => _submit(),
                          decoration: InputDecoration(
                            labelText: 'Contraseña',
                            hintText: _isRegister
                                ? 'Mínimo 6 caracteres'
                                : 'Tu contraseña',
                            prefixIcon: const Icon(Icons.lock_outline_rounded),
                            suffixIcon: IconButton(
                              onPressed: () => setState(
                                () => _obscurePassword = !_obscurePassword,
                              ),
                              icon: Icon(
                                _obscurePassword
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),

                        if (_errorText != null) ...[
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.errorContainer
                                  .withValues(alpha: 0.65),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.error_outline_rounded,
                                  size: 18,
                                  color: scheme.error,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _errorText!,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: scheme.onErrorContainer,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],

                        const SizedBox(height: 20),
                        FilledButton(
                          onPressed: _submitting ? null : _submit,
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 15),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: _submitting
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.2,
                                    color: Colors.white,
                                  ),
                                )
                              : Text(
                                  _isRegister
                                      ? 'Crear cuenta'
                                      : 'Iniciar sesión',
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        provider.serverConnected
                            ? Icons.cloud_done_outlined
                            : Icons.cloud_outlined,
                        size: 16,
                        color: provider.serverConnected
                            ? Colors.green.shade700
                            : scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        provider.serverConnected
                            ? 'Conectado al servidor'
                            : 'Servidor: ${provider.serverUrl.isEmpty ? 'sin configurar' : 'listo'}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ModeTab extends StatelessWidget {
  const _ModeTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(
          color: selected ? scheme.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? scheme.primary : scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
