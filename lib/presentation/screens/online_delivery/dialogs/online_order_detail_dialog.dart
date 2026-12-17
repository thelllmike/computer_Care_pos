import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/formatters.dart';
import '../../../../data/models/online_order_model.dart';
import '../../../../data/services/online_order_sale_service.dart';
import '../../../providers/online_delivery/online_delivery_provider.dart';
import '../widgets/order_status_chip.dart';
import 'assign_serials_dialog.dart';

class OnlineOrderDetailDialog extends ConsumerWidget {
  final String orderId;

  const OnlineOrderDetailDialog({super.key, required this.orderId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orderAsync = ref.watch(onlineOrderDetailProvider(orderId));
    final actionState = ref.watch(onlineOrderActionProvider);

    ref.listen<OnlineOrderActionState>(onlineOrderActionProvider,
        (prev, next) {
      if (next.isSuccess && !(prev?.isSuccess ?? false)) {
        displayInfoBar(context, builder: (ctx, close) {
          final data = next.resultData;
          String msg = 'Order updated successfully.';
          if (data != null && data['invoice_number'] != null) {
            msg = 'Order shipped. Invoice: ${data['invoice_number']}';
          } else if (data != null && data['message'] != null) {
            msg = data['message'] as String;
          }
          return InfoBar(
            title: const Text('Success'),
            content: Text(msg),
            severity: InfoBarSeverity.success,
            onClose: close,
          );
        });
        ref.read(onlineOrderActionProvider.notifier).reset();
      }
      if (next.error != null && prev?.error == null) {
        displayInfoBar(context, builder: (ctx, close) {
          return InfoBar(
            title: const Text('Error'),
            content: Text(next.error!),
            severity: InfoBarSeverity.error,
            onClose: close,
          );
        });
        ref.read(onlineOrderActionProvider.notifier).reset();
      }
    });

    return ContentDialog(
      constraints: const BoxConstraints(maxWidth: 720),
      title: orderAsync.when(
        data: (o) => o != null
            ? Row(
                children: [
                  Expanded(child: Text('Order ${o.orderNumber}')),
                  OrderStatusChip(status: o.deliveryStatus),
                ],
              )
            : const Text('Order Detail'),
        loading: () => const Text('Loading...'),
        error: (_, __) => const Text('Order Detail'),
      ),
      content: orderAsync.when(
        data: (order) {
          if (order == null) {
            return const Center(child: Text('Order not found.'));
          }
          return SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── Customer & Address ─────────────────────────
                _SectionCard(
                  title: 'Customer Details',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _DetailRow(
                          label: 'Name',
                          value: order.displayCustomerName),
                      if (order.customerPhone != null)
                        _DetailRow(
                            label: 'Phone',
                            value: order.customerPhone!),
                      _DetailRow(
                          label: 'Address',
                          value: order.customerAddress),
                      _DetailRow(label: 'Source', value: order.sourceLabel),
                      if (order.platformOrderRef != null)
                        _DetailRow(
                            label: 'Daraz Order',
                            value: order.platformOrderRef!),
                      if (order.shipByDate != null)
                        _DetailRow(
                            label: 'Ship By',
                            value: Formatters.date(order.shipByDate!.toLocal()) +
                                (order.isLateToShip ? '  — LATE, ship now' : ''),
                            bold: order.isLateToShip),
                      _DetailRow(
                          label: 'Order Date',
                          value:
                              Formatters.dateTime(order.orderDate.toLocal())),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // ── Items ──────────────────────────────────────
                _SectionCard(
                  title: 'Items',
                  child: order.items.isEmpty
                      ? const Text('No items.')
                      : Column(
                          children: [
                            // Header
                            const Row(
                              children: [
                                Expanded(
                                    flex: 4,
                                    child: Text('Product',
                                        style: TextStyle(
                                            fontWeight:
                                                FontWeight.w600))),
                                Expanded(
                                    flex: 1,
                                    child: Text('Qty',
                                        style: TextStyle(
                                            fontWeight:
                                                FontWeight.w600))),
                                Expanded(
                                    flex: 2,
                                    child: Text('Unit Price',
                                        style: TextStyle(
                                            fontWeight:
                                                FontWeight.w600))),
                                Expanded(
                                    flex: 2,
                                    child: Text('Total',
                                        style: TextStyle(
                                            fontWeight:
                                                FontWeight.w600))),
                                Expanded(
                                    flex: 2,
                                    child: Text('Serials',
                                        style: TextStyle(
                                            fontWeight:
                                                FontWeight.w600))),
                              ],
                            ),
                            const Divider(),
                            ...order.items.map((item) => Padding(
                                  padding: const EdgeInsets.symmetric(
                                      vertical: 4),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        flex: 4,
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(item.productName ??
                                                item.productId),
                                            if (item.requiresSerial)
                                              Text(
                                                'Requires Serial',
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  color: const Color(
                                                          0xFF8764B8)
                                                      .withValues(alpha: 0.8),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      Expanded(
                                          flex: 1,
                                          child:
                                              Text('${item.quantity}')),
                                      Expanded(
                                        flex: 2,
                                        child: Text(Formatters.currency(
                                            item.unitPrice)),
                                      ),
                                      Expanded(
                                        flex: 2,
                                        child: Text(
                                          Formatters.currency(
                                              item.totalPrice),
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w600),
                                        ),
                                      ),
                                      Expanded(
                                        flex: 2,
                                        child: item.requiresSerial
                                            ? _SerialBadge(
                                                assigned:
                                                    item.serials.length,
                                                required: item.quantity,
                                                canAssign: _canAssignSerials(
                                                    order.deliveryStatus),
                                                onAssign: () =>
                                                    _showAssignSerials(
                                                        context,
                                                        order,
                                                        item),
                                              )
                                            : const Text('—'),
                                      ),
                                    ],
                                  ),
                                )),
                          ],
                        ),
                ),
                const SizedBox(height: 12),

                // ── Financials ─────────────────────────────────
                _SectionCard(
                  title: 'Financials',
                  child: Column(
                    children: [
                      _DetailRow(
                          label: 'Subtotal',
                          value: Formatters.currency(order.subtotal)),
                      if (order.deliveryFee > 0)
                        _DetailRow(
                            label: 'Delivery Fee',
                            value:
                                Formatters.currency(order.deliveryFee)),
                      if (order.discountAmount > 0)
                        _DetailRow(
                            label: 'Discount',
                            value: Formatters.currency(
                                order.discountAmount)),
                      _DetailRow(
                          label: 'Total',
                          value: Formatters.currency(order.totalAmount),
                          bold: true),
                      _DetailRow(
                          label: 'Payment',
                          value: paymentLabel(order.paymentMethod) +
                              (order.isPrepaid ? ' (Prepaid)' : '')),
                      if (order.shopPaysDelivery)
                        _DetailRow(
                            label: 'Delivery',
                            value: 'Free to customer — shop pays '
                                '${Formatters.currency(order.shopDeliveryCost)}'),
                      if (order.penaltyAmount > 0)
                        _DetailRow(
                            label: 'Penalties',
                            value: '- ${Formatters.currency(order.penaltyAmount)}'),
                      if (order.penaltyAmount > 0 && order.isShippedOrDelivered)
                        _DetailRow(
                            label: 'Sale after',
                            value: Formatters.currency(order.netSale),
                            bold: true),
                      if (order.settlementStatus != 'NONE')
                        _DetailRow(
                            label: 'Payout',
                            value: order.awaitingSettlement
                                ? 'Waiting for ${order.isDaraz ? 'Daraz' : 'courier'} — '
                                    '${Formatters.currency(order.expectedPayout)} expected'
                                : 'Received ${Formatters.currency(order.settledAmount)}'
                                    '${order.settlementFees > 0 ? ' (fees ${Formatters.currency(order.settlementFees)})' : ''}'
                                    '${order.settledAt != null ? ' on ${Formatters.date(order.settledAt!.toLocal())}' : ''}'),
                    ],
                  ),
                ),

                // ── Shipping info ──────────────────────────────
                ...[
                  const SizedBox(height: 12),
                  _SectionCard(
                    title: 'Shipping',
                    child: Column(
                      children: [
                        _TrackingEditor(
                            key: ValueKey('tracking-${order.trackingNumber}'),
                            order: order),
                        if (order.shippedAt != null)
                          _DetailRow(
                              label: 'Shipped At',
                              value: Formatters.dateTime(
                                  order.shippedAt!.toLocal())),
                        if (order.deliveredAt != null)
                          _DetailRow(
                              label: 'Delivered At',
                              value: Formatters.dateTime(
                                  order.deliveredAt!.toLocal())),
                        if (order.linkedSaleId != null)
                          _DetailRow(
                              label: 'Linked Sale',
                              value: order.linkedSaleId!),
                      ],
                    ),
                  ),
                ],

                if (order.deliveryStatus == 'RETURNED') ...[
                  const SizedBox(height: 12),
                  _SectionCard(
                    title: 'Return',
                    child: Column(
                      children: [
                        if (order.returnedAt != null)
                          _DetailRow(
                              label: 'Returned',
                              value: Formatters.dateTime(order.returnedAt!.toLocal())),
                        _DetailRow(
                            label: 'Return Cost',
                            value: Formatters.currency(order.returnCost),
                            bold: true),
                        if (order.returnReason != null)
                          _DetailRow(label: 'Reason', value: order.returnReason!),
                      ],
                    ),
                  ),
                ],

                if (order.notes != null) ...[
                  const SizedBox(height: 12),
                  _SectionCard(
                    title: 'Notes',
                    child: Text(order.notes!),
                  ),
                ],
              ],
            ),
          );
        },
        loading: () => const Center(child: ProgressRing()),
        error: (e, _) =>
            Center(child: Text('Failed to load order: $e')),
      ),
      actions: [
        Button(
          child: const Text('Close'),
          onPressed: () => Navigator.of(context).pop(),
        ),
        ...orderAsync.when(
          data: (order) =>
              order != null ? _buildActionButtons(context, ref, order, actionState) : [],
          loading: () => [],
          error: (_, __) => [],
        ),
      ],
    );
  }

  List<Widget> _buildActionButtons(
    BuildContext context,
    WidgetRef ref,
    OnlineOrderModel order,
    OnlineOrderActionState actionState,
  ) {
    final status = order.deliveryStatus;
    final isLoading = actionState.isLoading;

    Widget loadingIndicator() => const SizedBox(
        width: 16, height: 16, child: ProgressRing(strokeWidth: 2));

    final buttons = <Widget>[];

    switch (status) {
      case 'PENDING':
        buttons.add(FilledButton(
          onPressed: isLoading
              ? null
              : () => ref
                  .read(onlineOrderActionProvider.notifier)
                  .updateStatus(orderId, 'CONFIRMED'),
          child: isLoading ? loadingIndicator() : const Text('Confirm Order'),
        ));
        buttons.add(Button(
          style: ButtonStyle(
              backgroundColor: WidgetStateProperty.all(
                  const Color(0xFFD13438).withValues(alpha: 0.1))),
          onPressed: isLoading
              ? null
              : () => _confirmCancel(context, ref),
          child: const Text('Cancel',
              style: TextStyle(color: Color(0xFFD13438))),
        ));
        break;

      case 'CONFIRMED':
        buttons.add(FilledButton(
          onPressed: isLoading
              ? null
              : () => ref
                  .read(onlineOrderActionProvider.notifier)
                  .updateStatus(orderId, 'PACKED'),
          child: isLoading
              ? loadingIndicator()
              : const Text('Mark as Packed'),
        ));
        buttons.add(Button(
          style: ButtonStyle(
              backgroundColor: WidgetStateProperty.all(
                  const Color(0xFFD13438).withValues(alpha: 0.1))),
          onPressed: isLoading
              ? null
              : () => _confirmCancel(context, ref),
          child: const Text('Cancel',
              style: TextStyle(color: Color(0xFFD13438))),
        ));
        break;

      case 'PACKED':
        final canShip = _canMarkShipped(order);
        buttons.add(FilledButton(
          onPressed: (isLoading || !canShip)
              ? null
              : () => _shipWithTracking(context, ref, order),
          child: isLoading
              ? loadingIndicator()
              : const Text('Mark as Shipped'),
        ));
        if (!canShip) {
          buttons.add(const Tooltip(
            message: 'Assign serials to all serialized items first',
            child: Icon(FluentIcons.info,
                size: 16, color: Color(0xFFFF8C00)),
          ));
        }
        buttons.add(Button(
          style: ButtonStyle(
              backgroundColor: WidgetStateProperty.all(
                  const Color(0xFFD13438).withValues(alpha: 0.1))),
          onPressed: isLoading
              ? null
              : () => _confirmCancel(context, ref),
          child: const Text('Cancel',
              style: TextStyle(color: Color(0xFFD13438))),
        ));
        break;

      case 'SHIPPED':
        buttons.add(FilledButton(
          onPressed: isLoading
              ? null
              : () => ref
                  .read(onlineOrderActionProvider.notifier)
                  .markDelivered(orderId),
          child: isLoading
              ? loadingIndicator()
              : const Text('Mark as Delivered'),
        ));
        break;
    }

    buttons.add(Button(
      onPressed: isLoading ? null : () => _addPenalty(context, ref, order),
      child: const Text('Add Penalty'),
    ));
    if (order.isShippedOrDelivered && order.awaitingSettlement) {
      buttons.add(Button(
        onPressed: isLoading ? null : () => _recordPayout(context, ref, order),
        child: const Text('Record Payout'),
      ));
    }
    if (order.isShippedOrDelivered) {
      buttons.add(Button(
        style: ButtonStyle(
            backgroundColor: WidgetStateProperty.all(
                const Color(0xFF8B4513).withValues(alpha: 0.1))),
        onPressed: isLoading ? null : () => _returnOrder(context, ref, order),
        child: const Text('Returned / Failed',
            style: TextStyle(color: Color(0xFFB5651D))),
      ));
    }

    return buttons;
  }

  bool _canAssignSerials(String status) =>
      status == 'PENDING' ||
      status == 'CONFIRMED' ||
      status == 'PACKED';

  bool _canMarkShipped(OnlineOrderModel order) {
    for (final item in order.items) {
      if (item.requiresSerial && item.serials.length < item.quantity) {
        return false;
      }
    }
    return true;
  }

  void _showAssignSerials(
    BuildContext context,
    OnlineOrderModel order,
    OnlineOrderItemModel item,
  ) {
    showDialog(
      context: context,
      builder: (context) => AssignSerialsDialog(
        order: order,
        item: item,
      ),
    );
  }

  void _confirmCancel(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => ContentDialog(
        title: const Text('Cancel Order'),
        content: const Text(
            'Are you sure you want to cancel this order?'),
        actions: [
          Button(
            child: const Text('No'),
            onPressed: () => Navigator.of(context).pop(false),
          ),
          FilledButton(
            style: ButtonStyle(
                backgroundColor: WidgetStateProperty.all(
                    const Color(0xFFD13438))),
            child: const Text('Yes, Cancel'),
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      ref
          .read(onlineOrderActionProvider.notifier)
          .updateStatus(orderId, 'CANCELLED');
    }
  }
}

// ──────────────────────────────────────────────────────────────
// Helper widgets
// ──────────────────────────────────────────────────────────────
String paymentLabel(String code) {
  switch (code) {
    case 'COD':
      return 'Cash on delivery';
    case 'DARAZ':
      return 'Paid via Daraz';
    case 'BANK':
    case 'BANK_TRANSFER':
      return 'Bank transfer';
    case 'CARD':
      return 'Card';
    case 'CASH':
      return 'Cash';
    default:
      return code;
  }
}

/// Asks how much actually arrived from Daraz / the courier.
Future<void> _recordPayout(
    BuildContext context, WidgetRef ref, OnlineOrderModel order) async {
  final controller =
      TextEditingController(text: order.expectedPayout.toStringAsFixed(2));
  final who = order.isDaraz ? 'Daraz' : 'the courier';
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setState) {
        final received = double.tryParse(controller.text) ?? 0;
        final fees = order.expectedPayout - received;
        return ContentDialog(
          title: const Text('Record Payout'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Order total: ${Formatters.currency(order.expectedPayout)}'),
              const SizedBox(height: 12),
              InfoLabel(
                label: 'Amount received from $who',
                child: TextBox(
                  controller: controller,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(height: 8),
              if (fees > 0.009)
                Text(
                  'Fees kept by $who: ${Formatters.currency(fees)} — '
                  'saved as an expense (Daraz / COD Fees).',
                  style: const TextStyle(fontSize: 12),
                ),
            ],
          ),
          actions: [
            Button(
                child: const Text('Cancel'),
                onPressed: () => Navigator.pop(dialogContext, false)),
            FilledButton(
                onPressed: received <= 0
                    ? null
                    : () => Navigator.pop(dialogContext, true),
                child: const Text('Save')),
          ],
        );
      },
    ),
  );
  if (ok != true) return;
  final received = double.tryParse(controller.text) ?? 0;
  await ref.read(onlineOrderActionProvider.notifier).markSettled(order.id, received);
}

/// A penalty from Daraz / the courier (late shipping, cancellation…).
Future<void> _addPenalty(
    BuildContext context, WidgetRef ref, OnlineOrderModel order) async {
  final amountController = TextEditingController();
  final noteController = TextEditingController();
  String reason = order.isLateToShip
      ? 'Late shipping'
      : order.deliveryStatus == 'CANCELLED'
          ? 'Seller cancellation / out of stock'
          : OnlineOrderAccountingService.penaltyReasons.first;
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setState) {
        final amount = double.tryParse(amountController.text) ?? 0;
        return ContentDialog(
          title: Text('Add Penalty — ${order.orderNumber}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InfoLabel(
                label: 'Penalty for',
                child: ComboBox<String>(
                  value: reason,
                  isExpanded: true,
                  items: [
                    for (final r in OnlineOrderAccountingService.penaltyReasons)
                      ComboBoxItem(value: r, child: Text(r)),
                  ],
                  onChanged: (v) => setState(() => reason = v ?? reason),
                ),
              ),
              const SizedBox(height: 12),
              InfoLabel(
                label: 'Amount',
                child: TextBox(
                  controller: amountController,
                  autofocus: true,
                  placeholder: '0.00',
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(height: 12),
              InfoLabel(
                label: 'Note (optional)',
                child: TextBox(
                  controller: noteController,
                  placeholder: 'e.g. Daraz statement reference',
                ),
              ),
              const SizedBox(height: 8),
              Text(
                (order.isShippedOrDelivered
                        ? 'Deducted from this order\'s sale (sales and profit go down)'
                        : 'No sale on this order, so saved as an expense (Online Returns & Penalties)') +
                    (order.awaitingSettlement
                        ? ', and taken off the payout you expect from ${order.isDaraz ? 'Daraz' : 'the courier'}.'
                        : '.'),
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
          actions: [
            Button(
                child: const Text('Cancel'),
                onPressed: () => Navigator.pop(dialogContext, false)),
            FilledButton(
                onPressed: amount <= 0 ? null : () => Navigator.pop(dialogContext, true),
                child: const Text('Add Penalty')),
          ],
        );
      },
    ),
  );
  if (ok != true) return;
  final amount = double.tryParse(amountController.text) ?? 0;
  final note = noteController.text.trim();
  await ref.read(onlineOrderActionProvider.notifier).addPenalty(order.id,
      amount: amount, reason: reason, note: note.isEmpty ? null : note);
}

/// Returned / failed delivery: stock back in, cost recorded.
Future<void> _returnOrder(
    BuildContext context, WidgetRef ref, OnlineOrderModel order) async {
  final costController = TextEditingController(text: '0');
  String reason = 'Customer refused / not available';
  final reasonController = TextEditingController();
  const reasons = [
    'Customer refused / not available',
    'Wrong address / could not deliver',
    'Customer returned item',
    'Damaged in delivery',
    'Wrong item sent',
    'Other',
  ];
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setState) => ContentDialog(
        title: Text('Return ${order.orderNumber}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
                'The items and serial numbers go back into stock and the sale '
                'is reversed. Check the items before you continue.'),
            const SizedBox(height: 12),
            InfoLabel(
              label: 'Reason',
              child: ComboBox<String>(
                value: reason,
                isExpanded: true,
                items: [
                  for (final r in reasons) ComboBoxItem(value: r, child: Text(r)),
                ],
                onChanged: (v) => setState(() => reason = v ?? reason),
              ),
            ),
            if (reason == 'Other') ...[
              const SizedBox(height: 8),
              TextBox(controller: reasonController, placeholder: 'Reason'),
            ],
            const SizedBox(height: 12),
            InfoLabel(
              label: order.isDaraz
                  ? 'Daraz penalty + return shipping (what this return cost you)'
                  : 'Return shipping / courier charge (what this return cost you)',
              child: TextBox(
                controller: costController,
                keyboardType: TextInputType.number,
              ),
            ),
          ],
        ),
        actions: [
          Button(
              child: const Text('Cancel'),
              onPressed: () => Navigator.pop(dialogContext, false)),
          FilledButton(
              child: const Text('Return Order'),
              onPressed: () => Navigator.pop(dialogContext, true)),
        ],
      ),
    ),
  );
  if (ok != true) return;
  final cost = double.tryParse(costController.text) ?? 0;
  final why = reason == 'Other' ? reasonController.text.trim() : reason;
  await ref
      .read(onlineOrderActionProvider.notifier)
      .returnOrder(order.id, returnCost: cost < 0 ? 0 : cost, reason: why);
}

/// Asks for the courier tracking number (optional), saves it, then ships.
Future<void> _shipWithTracking(
    BuildContext context, WidgetRef ref, OnlineOrderModel order) async {
  final controller = TextEditingController(text: order.trackingNumber ?? '');
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => ContentDialog(
      title: const Text('Mark as Shipped'),
      content: InfoLabel(
        label: 'Courier tracking number (optional)',
        child: TextBox(
          controller: controller,
          autofocus: true,
          placeholder: 'e.g. CP123456789LK',
          onSubmitted: (_) => Navigator.pop(dialogContext, true),
        ),
      ),
      actions: [
        Button(
            child: const Text('Cancel'),
            onPressed: () => Navigator.pop(dialogContext, false)),
        FilledButton(
            child: const Text('Ship Order'),
            onPressed: () => Navigator.pop(dialogContext, true)),
      ],
    ),
  );
  if (ok != true) return;

  final notifier = ref.read(onlineOrderActionProvider.notifier);
  final tracking = controller.text.trim();
  if (tracking != (order.trackingNumber ?? '')) {
    final saved = await notifier.updateTrackingNumber(order.id, tracking);
    if (!saved) return;
  }
  await notifier.markShipped(order.id);
}

/// Inline editor for the courier tracking number (any status).
class _TrackingEditor extends ConsumerStatefulWidget {
  final OnlineOrderModel order;
  const _TrackingEditor({super.key, required this.order});

  @override
  ConsumerState<_TrackingEditor> createState() => _TrackingEditorState();
}

class _TrackingEditorState extends ConsumerState<_TrackingEditor> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.order.trackingNumber ?? '');
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _changed =>
      _controller.text.trim() != (widget.order.trackingNumber ?? '');

  Future<void> _save() async {
    setState(() => _saving = true);
    final ok = await ref
        .read(onlineOrderActionProvider.notifier)
        .updateTrackingNumber(widget.order.id, _controller.text);
    if (!mounted) return;
    setState(() => _saving = false);
    displayInfoBar(context, builder: (context, close) => InfoBar(
          title: Text(ok ? 'Tracking number saved' : 'Could not save tracking number'),
          severity: ok ? InfoBarSeverity.success : InfoBarSeverity.error,
          onClose: close,
        ));
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          SizedBox(
            width: 110,
            child: Text('Tracking', style: TextStyle(color: Colors.grey[120], fontSize: 13)),
          ),
          Expanded(
            child: TextBox(
              controller: _controller,
              placeholder: 'Add courier tracking number',
              enabled: !_saving,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _changed ? _save() : null,
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: (_saving || !_changed) ? null : _save,
            child: _saving
                ? const SizedBox(width: 14, height: 14, child: ProgressRing(strokeWidth: 2))
                : const Text('Save'),
          ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final Widget child;

  const _SectionCard({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: FluentTheme.of(context).typography.bodyStrong),
            const SizedBox(height: 8),
            child,
          ],
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;
  final bool bold;

  const _DetailRow({
    required this.label,
    required this.value,
    this.bold = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(
            width: 110,
            child: Text(
              '$label:',
              style: TextStyle(color: Colors.grey[120], fontSize: 13),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontWeight: bold ? FontWeight.bold : FontWeight.normal,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SerialBadge extends StatelessWidget {
  final int assigned;
  final int required;
  final bool canAssign;
  final VoidCallback onAssign;

  const _SerialBadge({
    required this.assigned,
    required this.required,
    required this.canAssign,
    required this.onAssign,
  });

  @override
  Widget build(BuildContext context) {
    final isFull = assigned >= required;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding:
              const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: isFull
                ? const Color(0xFF107C10).withValues(alpha: 0.15)
                : const Color(0xFFFF8C00).withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            '$assigned/$required',
            style: TextStyle(
              fontSize: 11,
              color: isFull
                  ? const Color(0xFF107C10)
                  : const Color(0xFFFF8C00),
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (canAssign) ...[
          const SizedBox(width: 4),
          IconButton(
            icon: const Icon(FluentIcons.edit, size: 12),
            onPressed: onAssign,
          ),
        ],
      ],
    );
  }
}
