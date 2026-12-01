import 'package:flutter/material.dart';

import '../../core/utils/money.dart';
import '../../data/models/shift.dart';

/// Clear "taken in cash" vs "taken by card" tiles. "Other" only appears when something
/// else (voucher, account…) was used.
class PaymentSplitStrip extends StatelessWidget {
  const PaymentSplitStrip({super.key, required this.split, this.title = 'Takings by payment type'});

  final PaymentSplit split;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget tile(IconData icon, String label, int pence, int count, Color color) => Expanded(
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: color.withValues(alpha: 0.35)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(icon, size: 18, color: color),
                const SizedBox(width: 6),
                Text(label, style: theme.textTheme.labelLarge?.copyWith(color: color, fontWeight: FontWeight.w700)),
              ]),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(formatPence(pence), style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
              ),
              Text(count == 1 ? '1 payment' : '$count payments', style: theme.textTheme.bodySmall),
            ]),
          ),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (title != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(title!, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700))),
      Row(children: [
        tile(Icons.payments_outlined, 'Cash', split.cashPence, split.cashCount, const Color(0xFF2E9E5B)),
        const SizedBox(width: 10),
        tile(Icons.credit_card, 'Card', split.cardPence, split.cardCount, const Color(0xFF2F6FDE)),
        if (split.otherCount > 0 || split.otherPence != 0) ...[
          const SizedBox(width: 10),
          tile(Icons.receipt_long_outlined, 'Other', split.otherPence, split.otherCount, const Color(0xFF8A6D1F)),
        ],
      ]),
    ]);
  }
}
