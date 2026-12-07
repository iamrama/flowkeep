import 'package:flow_keep/flow_keep.dart';
import 'package:flutter/material.dart';

import '../../app/flow_controller.dart';
import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../app/workflows.dart';
import '../completion/completion_screen.dart';

const _products = {
  'headphones': ('Wireless Headphones', 2499),
  'keyboard': ('Mechanical Keyboard', 3999),
  'stand': ('Laptop Stand', 1299),
};

/// A second journey, showing that FlowKeep is not specific to identity forms.
class CheckoutFlowScreen extends StatefulWidget {
  const CheckoutFlowScreen({
    super.key,
    required this.workflow,
    required this.initial,
    this.restored = false,
  });

  final FlowWorkflow workflow;
  final FlowCheckpoint initial;
  final bool restored;

  @override
  State<CheckoutFlowScreen> createState() => _CheckoutFlowScreenState();
}

class _CheckoutFlowScreenState extends State<CheckoutFlowScreen>
    with FlowStepsMixin<CheckoutFlowScreen> {
  @override
  FlowWorkflow get workflow => widget.workflow;
  @override
  FlowCheckpoint get initialCheckpoint => widget.initial;

  late final Map<String, int> _cart = {
    for (final entry
        in (widget.initial.data['cart'] as Map<String, Object?>? ?? const {})
            .entries)
      entry.key: entry.value! as int,
  };
  late final _address = TextEditingController(
    text: widget.initial.data['address'] as String? ?? '',
  );
  late String _delivery =
      widget.initial.data['delivery'] as String? ?? 'standard';
  late String _payment = widget.initial.data['payment'] as String? ?? 'card';
  final _card = TextEditingController();

  @override
  void dispose() {
    _address.dispose();
    _card.dispose();
    super.dispose();
  }

  int get _total => _cart.entries.fold(
        _delivery == 'express' ? 149 : 0,
        (sum, e) => sum + (_products[e.key]?.$2 ?? 0) * e.value,
      );

  void _quantity(String id, int delta) {
    setState(() {
      final next = (_cart[id] ?? 0) + delta;
      next <= 0 ? _cart.remove(id) : _cart[id] = next;
    });
    autosave.update(data: {'cart': Map<String, int>.of(_cart)});
  }

  Future<void> _continue() => guarded(() async {
        if (step == 'cart' && _cart.isEmpty) {
          showMessage(context, 'Add at least one item');
          return;
        }
        if (step == 'delivery' && _address.text.trim().isEmpty) {
          showMessage(context, 'Enter a delivery address');
          return;
        }
        await goTo(workflow.steps[stepIndex + 1], completeCurrent: true);
      });

  Future<void> _placeOrder() => guarded(() async {
        await workflow.complete();
        if (!mounted) return;
        await Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => CompletionScreen(
              title: 'Order placed',
              message: 'Demo order of ₹$_total. Nothing was charged.',
            ),
          ),
        );
      });

  @override
  Widget build(BuildContext context) {
    final ids = workflow.steps;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) back();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: BackButton(onPressed: back),
          title: const Text('Checkout Flow'),
          actions: [
            IconButton(
              tooltip: 'Save and exit',
              icon: const Icon(Icons.close),
              onPressed: exitFlow,
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              StepHeader(
                labels: [for (final s in checkoutWorkflow.steps.values) s.$1],
                current: stepIndex,
                completed: {for (final s in completed) ids.indexOf(s)},
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text(
                      checkoutWorkflow.stepTitle(step),
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (widget.restored &&
                        step == initialCheckpoint.currentStep)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 12),
                        child: Text(
                          'Your previous progress has been restored.',
                          style: TextStyle(color: AppColors.accent),
                        ),
                      ),
                    ...switch (step) {
                      'cart' => _cartStep(),
                      'delivery' => _deliveryStep(),
                      _ => _paymentStep(),
                    },
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(
                  children: [
                    SaveStatus(savedAt: savedAt, failed: saveFailed),
                    FilledButton(
                      onPressed: busy
                          ? null
                          : step == 'payment'
                              ? _placeOrder
                              : _continue,
                      child: Text(
                        step == 'payment'
                            ? 'Place Order • ₹$_total'
                            : 'Save & Continue',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _cartStep() => [
        for (final entry in _products.entries)
          AppCard(
            child: Row(
              children: [
                Expanded(child: Text('${entry.value.$1}\n₹${entry.value.$2}')),
                IconButton(
                  tooltip: 'Remove one ${entry.value.$1}',
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: () => _quantity(entry.key, -1),
                ),
                Text('${_cart[entry.key] ?? 0}'),
                IconButton(
                  tooltip: 'Add one ${entry.value.$1}',
                  icon: const Icon(Icons.add_circle_outline),
                  onPressed: () => _quantity(entry.key, 1),
                ),
              ],
            ),
          ),
      ];

  Widget _choice(
    String label,
    String value,
    String selected,
    VoidCallback onTap,
  ) =>
      AppCard(
        highlighted: value == selected,
        onTap: onTap,
        child: Row(
          children: [
            Icon(
              value == selected
                  ? Icons.radio_button_checked
                  : Icons.radio_button_off,
              color: AppColors.accent,
            ),
            const SizedBox(width: 12),
            Text(label),
          ],
        ),
      );

  List<Widget> _deliveryStep() {
    void select(String value) {
      setState(() => _delivery = value);
      autosave.update(data: {'delivery': value});
    }

    return [
      TextField(
        controller: _address,
        maxLines: 3,
        decoration: const InputDecoration(labelText: 'Delivery address'),
        onChanged: (v) => autosave.update(data: {'address': v}),
      ),
      const SizedBox(height: 14),
      _choice(
        'Standard (free)',
        'standard',
        _delivery,
        () => select('standard'),
      ),
      _choice('Express (₹149)', 'express', _delivery, () => select('express')),
    ];
  }

  List<Widget> _paymentStep() {
    void select(String value) {
      setState(() => _payment = value);
      autosave.update(data: {'payment': value});
    }

    return [
      _choice('Card', 'card', _payment, () => select('card')),
      _choice('UPI', 'upi', _payment, () => select('upi')),
      _choice('Cash on delivery', 'cod', _payment, () => select('cod')),
      if (_payment == 'card') ...[
        TextField(
          controller: _card,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Card number (demo, use fake digits)',
          ),
          // Passed to FlowKeep on purpose: "cardNumber" is a blocked key.
          onChanged: (v) => autosave.update(data: {'cardNumber': v}),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Text(
            'Card details are never saved by FlowKeep.',
            style: TextStyle(fontSize: 12, color: AppColors.muted),
          ),
        ),
      ],
      Text(
        '${_cart.values.fold(0, (a, b) => a + b)} item(s) • '
        '${_address.text}',
      ),
    ];
  }
}
