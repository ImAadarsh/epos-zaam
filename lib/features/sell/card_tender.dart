import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/hardware/payments/card_terminal.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/dialogs.dart';
import '../../data/models/sale.dart';

/// "Take by card": pays the WHOLE [amountPence] by card (no partial / no tip prompts).
///
/// * Standalone card machine (the default): the payment is recorded straight away as a card
///   payment — the cashier has already taken it on the machine, so there is no extra prompt.
/// * Integrated reader (e.g. SumUp Solo): the reader is charged and this waits for approval.
///
/// Returns the card payment to record, or null if it was declined / cancelled.
Future<SalePayment?> takeCardPaymentInFull(BuildContext context, WidgetRef ref, int amountPence) async {
  if (amountPence <= 0) return null;
  final terminal = ref.read(cardTerminalProvider);

  if (terminal.manualConfirmation) {
    return SalePayment(method: PaymentMethod.card, amountPence: amountPence, provider: terminal.providerCode);
  }

  final reference = 'POS ${DateTime.now().millisecondsSinceEpoch}';
  final status = ValueNotifier<String>('Connecting to ${terminal.name}…');
  final future = terminal.charge(amountPence: amountPence, reference: reference, onStatus: (s) => status.value = s);
  if (!context.mounted) return null;
  final result = await showDialog<CardResult>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      future.then((r) {
        if (ctx.mounted) Navigator.pop(ctx, r);
      });
      return AlertDialog(
        title: Text('${terminal.name} · ${formatPence(amountPence)}'),
        content: ValueListenableBuilder<String>(
          valueListenable: status,
          builder: (_, s, _) => Row(children: [const CircularProgressIndicator(), const SizedBox(width: 20), Expanded(child: Text(s))]),
        ),
        actions: [TextButton(onPressed: () => terminal.cancel(), child: const Text('Cancel on reader'))],
      );
    },
  );
  status.dispose();
  if (result == null) return null;
  if (result.approved) {
    return SalePayment(
      method: PaymentMethod.card,
      amountPence: amountPence,
      provider: result.provider ?? terminal.providerCode,
      reference: result.reference,
      cardBrand: result.cardBrand,
      cardLast4: result.last4,
    );
  }
  if (context.mounted) showMessage(context, result.message ?? 'Card payment ${result.outcome.name}', error: true);
  return null;
}
