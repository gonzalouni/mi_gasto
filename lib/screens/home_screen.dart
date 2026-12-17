import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/receipt.dart';
import '../models/transaction.dart';
import '../providers/accounts_provider.dart';
import '../providers/categories_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/transactions_provider.dart';
import '../utils/formatters.dart';
import '../widgets/app_icon.dart';
import '../widgets/balance_card.dart';
import '../widgets/transaction_tile.dart';
import 'accounts_screen.dart';
import 'add_transaction_screen.dart';
import 'budgets_screen.dart';
import 'payments_screen.dart';
import 'reports_screen.dart';
import 'scan_receipt_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final List<Widget> _pages;
  int _index = 0;
  int? _previousIndex;
  int _direction = 1;

  static const _titles = ['MiGasto', 'Reportes', 'Presupuestos', 'Cuentas', 'Ajustes'];

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
      value: 1,
    )..addStatusListener(_handleAnimationStatus);
    _pages = const [
      _SummaryTab(),
      ReportsScreen(),
      BudgetsScreen(),
      AccountsScreen(),
      SettingsScreen(),
    ];
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _handleAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && mounted) {
      setState(() => _previousIndex = null);
    }
  }

  void _goTo(int index) {
    if (index == _index) return;
    FocusScope.of(context).unfocus();
    _controller.stop();
    setState(() {
      _previousIndex = _index;
      _direction = index > _index ? 1 : -1;
      _index = index;
    });
    _controller.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: Text(
            _titles[_index],
            key: ValueKey(_index),
          ),
        ),
      ),
      body: Stack(
        fit: StackFit.expand,
        children: _buildPages(),
      ),
      floatingActionButton: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        transitionBuilder: (child, animation) => ScaleTransition(
          scale: animation,
          child: FadeTransition(opacity: animation, child: child),
        ),
        child: _index == 0
            ? FloatingActionButton.extended(
                key: const ValueKey('add-fab'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                      builder: (_) => const AddTransactionScreen()),
                ),
                icon: const AppIcon('add'),
                label: const Text('Añadir'),
              )
            : const SizedBox.shrink(key: ValueKey('no-fab')),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: _goTo,
        destinations: [
          NavigationDestination(
            icon: AppIcon('home'),
            label: 'Resumen',
          ),
          NavigationDestination(
            icon: AppIcon('chartPie'),
            label: 'Reportes',
          ),
          NavigationDestination(
            icon: AppIcon('checklist'),
            label: 'Presup.',
          ),
          NavigationDestination(
            icon: AppIcon('wallet'),
            label: 'Cuentas',
          ),
          NavigationDestination(
            icon: AppIcon('settings'),
            label: 'Ajustes',
          ),
        ],
      ),
    );
  }

  List<Widget> _buildPages() {
    final children = <Widget>[];
    for (var i = 0; i < _pages.length; i++) {
      if (i == _index) continue;
      children.add(
        _AnimatedPage(
          key: ValueKey(i),
          controller: _controller,
          isCurrent: false,
          isPrevious: i == _previousIndex,
          direction: _direction,
          child: _pages[i],
        ),
      );
    }
    children.add(
      _AnimatedPage(
        key: ValueKey(_index),
        controller: _controller,
        isCurrent: true,
        isPrevious: false,
        direction: _direction,
        child: _pages[_index],
      ),
    );
    return children;
  }
}

class _AnimatedPage extends StatelessWidget {
  const _AnimatedPage({
    super.key,
    required this.child,
    required this.controller,
    required this.isCurrent,
    required this.isPrevious,
    required this.direction,
  });

  final Widget child;
  final Animation<double> controller;
  final bool isCurrent;
  final bool isPrevious;
  final int direction;

  @override
  Widget build(BuildContext context) {
    final active = isCurrent || isPrevious;
    return AnimatedBuilder(
      animation: controller,
      child: TickerMode(enabled: active, child: child),
      builder: (context, child) {
        final t =
            active ? Curves.easeInOutCubic.transform(controller.value) : 0.0;
        final double dx;
        final double opacity;
        if (isCurrent) {
          dx = direction * (1 - t) * 0.22;
          opacity = t;
        } else if (isPrevious) {
          dx = -direction * t * 0.12;
          opacity = 1 - t;
        } else {
          dx = 0;
          opacity = 0;
        }
        return IgnorePointer(
          ignoring: !isCurrent,
          child: ExcludeSemantics(
            excluding: !isCurrent,
            child: Opacity(
              opacity: opacity.clamp(0.0, 1.0),
              child: FractionalTranslation(
                translation: Offset(dx, 0),
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SummaryTab extends StatefulWidget {
  const _SummaryTab();

  @override
  State<_SummaryTab> createState() => _SummaryTabState();
}

class _SummaryTabState extends State<_SummaryTab> {
  String _query = '';
  String _typeFilter = 'all';

  @override
  Widget build(BuildContext context) {
    return Consumer3<TransactionsProvider, SettingsProvider,
        CategoriesProvider>(
      builder: (context, transactions, settings, categories, _) {
        final query = _query.trim().toLowerCase();
        final visible = transactions.monthTransactions.where((t) {
          if (_typeFilter != 'all' && t.type != _typeFilter) return false;
          if (query.isEmpty) return true;
          final categoryName =
              categories.byId(t.categoryId)?.name.toLowerCase() ?? '';
          return t.note.toLowerCase().contains(query) ||
              categoryName.contains(query);
        }).toList();
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
          children: [
            _MonthSelector(
              month: transactions.selectedMonth,
              onChanged: transactions.selectMonth,
            ),
            const SizedBox(height: 8),
            TextField(
              decoration: InputDecoration(
                prefixIcon: const Padding(
                  padding: EdgeInsets.only(left: 12),
                  child: AppIcon('search', size: 18),
                ),
                prefixIconConstraints: const BoxConstraints(
                  minWidth: 34,
                  minHeight: 34,
                ),
                hintText: 'Buscar por nota o categoría',
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                _filterChip('Todos', 'all'),
                _filterChip('Gastos', 'expense'),
                _filterChip('Ingresos', 'income'),
                _filterChip('Transf.', 'transfer'),
              ],
            ),
            const SizedBox(height: 8),
            BalanceCard(
              summary: transactions.summary,
              currency: settings.currency,
            ),
            Card(
              margin: const EdgeInsets.only(top: 8),
              child: ListTile(
                onTap: () async {
                  final parsed = await Navigator.of(context).push<ParsedReceipt>(
                    MaterialPageRoute(
                      builder: (_) => const ScanReceiptScreen(),
                    ),
                  );
                  if (parsed == null || !context.mounted) return;
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => AddTransactionScreen(receipt: parsed),
                    ),
                  );
                },
                leading: const AppIcon('scan'),
                title: const Text('Escanear recibo'),
                subtitle: const Text('Completa un gasto desde una foto'),
                trailing: const AppIcon('caretRight', size: 20),
              ),
            ),
            Card(
              margin: const EdgeInsets.only(top: 8),
              child: ListTile(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const PaymentsScreen()),
                ),
                leading: const AppIcon('moneyTime'),
                title: const Text('Movimientos recurrentes'),
                subtitle: const Text('Gastos e ingresos programados'),
                trailing: const AppIcon('caretRight', size: 20),
              ),
            ),
            const SizedBox(height: 16),
            if (visible.isEmpty)
              const _EmptyState()
            else
              ..._groupedByDay(visible).entries.map(
                    (entry) => _DaySection(
                      day: entry.key,
                      transactions: entry.value,
                      currency: settings.currency,
                    ),
                  ),
          ],
        );
      },
    );
  }

  Widget _filterChip(String label, String value) => FilterChip(
        label: Text(label),
        selected: _typeFilter == value,
        onSelected: (_) => setState(() => _typeFilter = value),
      );

  Map<DateTime, List<AppTransaction>> _groupedByDay(
      List<AppTransaction> transactions) {
    final groups = <DateTime, List<AppTransaction>>{};
    for (final transaction in transactions) {
      final day = DateTime(transaction.date.year, transaction.date.month,
          transaction.date.day);
      groups.putIfAbsent(day, () => []).add(transaction);
    }
    final sorted = groups.entries.toList()
      ..sort((a, b) => b.key.compareTo(a.key));
    return {for (final entry in sorted) entry.key: entry.value};
  }
}

class _MonthSelector extends StatelessWidget {
  const _MonthSelector({required this.month, required this.onChanged});

  final DateTime month;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) {
    final label = capitalize(formatDate(month, "MMMM 'de' y"));
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        IconButton(
          icon: const AppIcon('caretLeft'),
          onPressed: () =>
              onChanged(DateTime(month.year, month.month - 1)),
        ),
        Text(label, style: Theme.of(context).textTheme.titleMedium),
        IconButton(
          icon: const AppIcon('caretRight'),
          onPressed: () =>
              onChanged(DateTime(month.year, month.month + 1)),
        ),
      ],
    );
  }
}

class _DaySection extends StatelessWidget {
  const _DaySection({
    required this.day,
    required this.transactions,
    required this.currency,
  });

  final DateTime day;
  final List<AppTransaction> transactions;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final categories = context.read<CategoriesProvider>();
    final accounts = context.read<AccountsProvider>();
    // Una transferencia entre cuentas no altera el total del día.
    final dayTotal = transactions.fold<double>(0, (sum, t) {
      if (t.isTransfer) return sum;
      return sum + (t.isIncome ? t.amount : -t.amount);
    });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              capitalize(formatDate(day, 'EEEE d MMM')),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            Text(
              formatMoney(dayTotal, currency),
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ],
        ),
        Card(
          margin: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              for (final transaction in transactions)
                TransactionTile(
                  transaction: transaction,
                  categoryName:
                      categories.byId(transaction.categoryId)?.name ??
                          'Sin categoría',
                  categoryIcon:
                      categories.byId(transaction.categoryId)?.icon ??
                          'label',
                  categoryColor:
                      categories.byId(transaction.categoryId)?.color ??
                          0xFF90A4AE,
                  accountName: transaction.isTransfer
                      ? '${accounts.byId(transaction.accountId)?.name ?? 'Cuenta'} → ${accounts.byId(transaction.toAccountId ?? '')?.name ?? 'Cuenta'}'
                      : accounts.byId(transaction.accountId)?.name ?? 'Cuenta',
                  currency: currency,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          AddTransactionScreen(existing: transaction),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(
        children: [
          AppIcon('receiptText',
              size: 64, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 16),
          Text('Aún no hay movimientos este mes',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          const Text('Toca "Añadir" para registrar tu primer gasto o ingreso.'),
        ],
      ),
    );
  }
}
