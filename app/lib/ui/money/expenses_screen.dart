import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../domain/models.dart';
import '../../strings.dart';
import '../export/export_actions.dart';
import '../widgets/money_text.dart';
import '../widgets/stat_card.dart';
import 'money_actions.dart';

/// All expenses, newest first (owner only; the route redirects workers).
/// Cancelled ones stay listed but do not count in the total.
class ExpensesScreen extends ConsumerWidget {
  const ExpensesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final expenses = [
      ...(ref.watch(expensesProvider).value ?? const <Expense>[]),
    ]..sort((a, b) => b.date.compareTo(a.date));
    final trucks = {
      for (final m in ref.watch(movementsProvider).value ?? const <Movement>[])
        if (m.kind == MovementKind.shipment) m.id: m,
    };
    final total = expenses
        .where((e) => !e.isCancelled)
        .fold(0, (s, e) => s + e.amountMillimes);
    return Scaffold(
      appBar: AppBar(
        title: const Text(S.expensesTitle),
        leading: BackButton(
          onPressed: () => context.canPop() ? context.pop() : context.go('/'),
        ),
        actions: [
          ExcelExportButton(
            sources: seasonExportSources,
            onPressed: () => exportSeasonExcel(context, ref),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/money/expenses/new'),
        icon: const Icon(Icons.add),
        label: const Text(S.newExpense),
      ),
      body: ListView(
        padding: const EdgeInsets.only(top: 8, bottom: 88),
        children: [
          SectionCard(
            title: S.expensesTotal,
            children: [
              MoneyText(
                total,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          SectionCard(
            title: S.expensesTitle,
            children: [
              if (expenses.isEmpty)
                const Text(S.noExpenses)
              else
                for (final e in expenses)
                  ExpenseTile(
                    expense: e,
                    truckPlate: trucks[e.truckMovementId]?.truck?.plate,
                  ),
            ],
          ),
        ],
      ),
    );
  }
}
