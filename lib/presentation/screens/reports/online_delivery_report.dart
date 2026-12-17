import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/formatters.dart';
import '../../../data/models/online_order_model.dart';
import '../../providers/online_delivery/online_delivery_provider.dart';
import '../online_delivery/widgets/order_status_chip.dart';
import 'report_charts.dart';

/// Orders that have been dispatched count as sales.
const _completed = {'SHIPPED', 'DELIVERED'};
const _open = {'PENDING', 'CONFIRMED', 'PACKED'};
const _statusOrder = ['PENDING', 'CONFIRMED', 'PACKED', 'SHIPPED', 'DELIVERED', 'CANCELLED', 'RETURNED'];
const _statusNames = {
  'PENDING': 'Pending',
  'CONFIRMED': 'Confirmed',
  'PACKED': 'Packed',
  'SHIPPED': 'Shipped',
  'DELIVERED': 'Delivered',
  'CANCELLED': 'Cancelled',
  'RETURNED': 'Returned',
};
// Same status colours as the order status chips (always shown with the label).
const _statusColors = {
  'PENDING': Color(0xFFFF8C00),
  'CONFIRMED': Color(0xFF0078D4),
  'PACKED': Color(0xFF8764B8),
  'SHIPPED': Color(0xFF4169E1),
  'DELIVERED': Color(0xFF107C10),
  'CANCELLED': Color(0xFFD13438),
  'RETURNED': Color(0xFF8B4513),
};

class OnlineReportData {
  final ReportPeriod period;
  final List<OnlineOrderModel> orders; // in period
  final List<OnlineOrderModel> prevOrders; // previous period
  final List<OnlineOrderItemModel> returnedItems; // items of returned orders in period
  final List<OnlineOrderModel> payoutDue; // all orders still waiting for payout
  OnlineReportData(this.period, this.orders, this.prevOrders,
      {this.returnedItems = const [], this.payoutDue = const []});

  static double salesOf(Iterable<OnlineOrderModel> o) =>
      o.where((x) => _completed.contains(x.deliveryStatus)).fold(0.0, (a, x) => a + x.netSale);

  List<OnlineOrderModel> get completed => orders.where((o) => _completed.contains(o.deliveryStatus)).toList();
  double get sales => salesOf(orders);
  double get prevSales => salesOf(prevOrders);
  double get profit => completed.fold(0.0, (a, o) => a + o.netProfit);
  double get deliveryFees => completed.fold(0.0, (a, o) => a + o.deliveryFee);
  double get openValue =>
      orders.where((o) => _open.contains(o.deliveryStatus)).fold(0.0, (a, o) => a + o.totalAmount);
  int get openCount => orders.where((o) => _open.contains(o.deliveryStatus)).length;
  int get lostCount => orders.where((o) => o.deliveryStatus == 'CANCELLED' || o.deliveryStatus == 'RETURNED').length;
  List<OnlineOrderModel> get returned => orders.where((o) => o.deliveryStatus == 'RETURNED').toList();
  double get returnCosts => returned.fold(0.0, (a, o) => a + o.returnCost);
  /// Penalties taken off sales (already in [sales] and [profit]).
  double get salePenalties => completed.fold(0.0, (a, o) => a + o.penaltyAmount);
  /// Penalties on orders with no sale (returned, cancelled…): a loss on top.
  double get otherPenalties =>
      orders.where((o) => !_completed.contains(o.deliveryStatus)).fold(0.0, (a, o) => a + o.penaltyAmount);
  double get fees => completed.fold(0.0, (a, o) => a + o.settlementFees);
  double get shopDelivery =>
      [...completed, ...returned].fold(0.0, (a, o) => a + (o.shopPaysDelivery ? o.shopDeliveryCost : 0));
  /// Gross profit after fees, free-delivery costs and return losses.
  double get netProfit =>
      completed.fold(0.0, (a, o) => a + o.netProfit + (o.shopPaysDelivery ? o.shopDeliveryCost : 0)) -
      fees -
      shopDelivery -
      returnCosts -
      otherPenalties;
  double get payoutDueTotal => payoutDue.fold(0.0, (a, o) => a + o.expectedPayout);
  double salesBy(String source) =>
      completed.where((o) => o.orderSource == source).fold(0.0, (a, o) => a + o.netSale);
  int returnsBy(String source) => returned.where((o) => o.orderSource == source).length;
  double returnCostBy(String source) =>
      returned.where((o) => o.orderSource == source).fold(0.0, (a, o) => a + o.returnCost);
  int get prevCompletedCount => prevOrders.where((o) => _completed.contains(o.deliveryStatus)).length;
}

final onlineReportProvider = FutureProvider.family<OnlineReportData, String>((ref, key) async {
  ref.watch(onlineOrdersRefreshProvider);
  final service = ref.watch(onlineDeliveryServiceProvider);
  final period = ReportPeriod.of(key);
  final prev = period.previous();
  final all = await service.fetchOrders();
  bool inRange(OnlineOrderModel o, ReportPeriod p) {
    final d = o.orderDate.toLocal();
    return !d.isBefore(p.start) && !d.isAfter(p.end);
  }

  final inPeriod = all.where((o) => inRange(o, period)).toList()
    ..sort((a, b) => b.orderDate.compareTo(a.orderDate));
  final returnedIds = inPeriod.where((o) => o.deliveryStatus == 'RETURNED').map((o) => o.id).toList();
  return OnlineReportData(
    period,
    inPeriod,
    all.where((o) => inRange(o, prev)).toList(),
    returnedItems: await service.fetchItemsForOrders(returnedIds),
    payoutDue: all.where((o) => o.isShippedOrDelivered && o.awaitingSettlement).toList(),
  );
});

class OnlineDeliveryReport extends ConsumerStatefulWidget {
  const OnlineDeliveryReport({super.key});

  @override
  ConsumerState<OnlineDeliveryReport> createState() => _OnlineDeliveryReportState();
}

class _OnlineDeliveryReportState extends ConsumerState<OnlineDeliveryReport> {
  String _period = '30d';

  List<DateTime> _buckets(ReportPeriod p) {
    final out = <DateTime>[];
    var cur = p.monthly ? DateTime(p.start.year, p.start.month) : DateTime(p.start.year, p.start.month, p.start.day);
    while (!cur.isAfter(p.end)) {
      out.add(cur);
      cur = p.monthly ? DateTime(cur.year, cur.month + 1) : DateTime(cur.year, cur.month, cur.day + 1);
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(onlineReportProvider(_period));
    final c = ChartColors.of(context);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            PeriodPicker(value: _period, onChanged: (v) => setState(() => _period = v)),
            const SizedBox(width: 12),
            Button(
              onPressed: () => ref.read(onlineOrdersRefreshProvider.notifier).state++,
              child: const Row(children: [Icon(FluentIcons.refresh, size: 14), SizedBox(width: 6), Text('Refresh')]),
            ),
          ]),
          const SizedBox(height: 20),
          async.when(
            loading: () => const Padding(padding: EdgeInsets.all(48), child: Center(child: ProgressRing())),
            error: (e, _) => InfoBar(
              title: const Text('Could not load online orders'),
              content: Text('$e\nOnline orders are read from the cloud, so check your internet connection.'),
              severity: InfoBarSeverity.error,
              isLong: true,
            ),
            data: (d) {
              final p = d.period;
              final buckets = _buckets(p);
              final index = {for (var i = 0; i < buckets.length; i++) buckets[i]: i};
              final salesPerBucket = List<double>.filled(buckets.length, 0);
              final ordersPerBucket = List<double>.filled(buckets.length, 0);
              for (final o in d.orders) {
                final ld = o.orderDate.toLocal();
                final b = p.monthly ? DateTime(ld.year, ld.month) : DateTime(ld.year, ld.month, ld.day);
                final i = index[b];
                if (i == null) continue;
                ordersPerBucket[i] += 1;
                if (_completed.contains(o.deliveryStatus)) salesPerBucket[i] += o.netSale;
              }
              final labels = buckets.map((b) => axisLabel(b, p.monthly)).toList();
              final tips = buckets.map((b) => tooltipLabel(b, p.monthly)).toList();
              final unit = p.monthly ? 'month' : 'day';

              final statusCounts = {for (final s in _statusOrder) s: 0};
              for (final o in d.orders) {
                statusCounts[o.deliveryStatus] = (statusCounts[o.deliveryStatus] ?? 0) + 1;
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Expanded(child: KpiTile(title: 'Online sales (after penalties)', value: Formatters.currency(d.sales), current: d.sales, previous: d.prevSales)),
                    const SizedBox(width: 12),
                    Expanded(child: KpiTile(title: 'Completed orders', value: '${d.completed.length}', current: d.completed.length.toDouble(), previous: d.prevCompletedCount.toDouble())),
                    const SizedBox(width: 12),
                    Expanded(child: KpiTile(title: 'Gross profit', value: Formatters.currency(d.profit), note: 'After penalties · delivery fees: ${Formatters.currency(d.deliveryFees)}')),
                    const SizedBox(width: 12),
                    Expanded(child: KpiTile(title: 'Open orders', value: '${d.openCount}', note: '${Formatters.currency(d.openValue)} not yet shipped')),
                  ])),
                  const SizedBox(height: 12),
                  IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Expanded(child: KpiTile(title: 'Net profit after costs', value: Formatters.currency(d.netProfit), note: 'After fees, free delivery and returns')),
                    const SizedBox(width: 12),
                    Expanded(child: KpiTile(title: 'Lost to returns & penalties', value: Formatters.currency(d.returnCosts + d.otherPenalties + d.salePenalties), note: '${Formatters.currency(d.salePenalties)} taken off sales · ${d.returned.length} returned')),
                    const SizedBox(width: 12),
                    Expanded(child: KpiTile(title: 'Daraz / COD fees', value: Formatters.currency(d.fees), note: 'Free delivery paid: ${Formatters.currency(d.shopDelivery)}')),
                    const SizedBox(width: 12),
                    Expanded(child: KpiTile(title: 'Waiting for payout', value: Formatters.currency(d.payoutDueTotal), note: '${d.payoutDue.length} order(s), all dates')),
                  ])),
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: ChartCard(
                          title: 'Daraz vs Direct',
                          subtitle: 'Sales and returns in this period',
                          child: HBarList(
                            color: c.series1,
                            items: [
                              for (final (code, name) in const [('DIRECT', 'Direct'), ('DARAZ', 'Daraz')])
                                if (d.salesBy(code) > 0 || d.returnsBy(code) > 0)
                                  HBarItem(name, d.salesBy(code), Formatters.currency(d.salesBy(code)),
                                      subLabel: '${d.returnsBy(code)} returned · lost ${Formatters.currency(d.returnCostBy(code))}'),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: ChartCard(
                          title: 'Most returned products',
                          subtitle: 'Units on returned orders',
                          child: HBarList(
                            color: c.series3,
                            emptyText: 'No returns in this period',
                            items: _topReturned(d.returnedItems),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  ChartCard(
                    title: 'Online sales trend',
                    subtitle: 'Value of shipped + delivered orders per $unit (by order date)',
                    child: TrendLineChart(
                      labels: labels,
                      tooltipLabels: tips,
                      series: [ChartSeries('Online sales', salesPerBucket, c.series1)],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: ChartCard(
                          title: 'Orders by status',
                          subtitle: '${d.orders.length} orders · ${d.lostCount} cancelled or returned',
                          child: HBarList(
                            color: c.series1,
                            items: [
                              for (final s in _statusOrder)
                                if ((statusCounts[s] ?? 0) > 0)
                                  HBarItem(_statusNames[s]!, statusCounts[s]!.toDouble(), '${statusCounts[s]}',
                                      color: _statusColors[s]),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: ChartCard(
                          title: 'Orders received',
                          subtitle: 'New orders per $unit',
                          child: TrendLineChart(
                            height: 200,
                            money: false,
                            labels: labels,
                            tooltipLabels: tips,
                            series: [ChartSeries('Orders', ordersPerBucket, c.series3)],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  ChartCard(
                    title: 'Orders in this period',
                    subtitle: d.orders.isEmpty ? null : 'Newest first',
                    child: d.orders.isEmpty
                        ? Text('No online orders in this period.', style: TextStyle(color: c.axisText))
                        : _OrdersTable(orders: d.orders),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

List<HBarItem> _topReturned(List<OnlineOrderItemModel> items) {
  final qty = <String, int>{};
  for (final i in items) {
    final name = i.productName ?? i.productId;
    qty[name] = (qty[name] ?? 0) + i.quantity;
  }
  final sorted = qty.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  return [
    for (final e in sorted.take(8)) HBarItem(e.key, e.value.toDouble(), '${e.value}'),
  ];
}

class _OrdersTable extends StatelessWidget {
  final List<OnlineOrderModel> orders;
  const _OrdersTable({required this.orders});

  @override
  Widget build(BuildContext context) {
    final c = ChartColors.of(context);
    TextStyle head = TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.axisText);
    TextStyle cell = TextStyle(fontSize: 12, color: c.primaryText);
    Widget row(List<Widget> cells, {bool header = false}) => Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.grid))),
          child: Row(children: [
            Expanded(flex: 2, child: cells[0]),
            Expanded(flex: 2, child: cells[1]),
            Expanded(flex: 3, child: cells[2]),
            Expanded(flex: 3, child: cells[3]),
            Expanded(flex: 2, child: Align(alignment: Alignment.centerRight, child: cells[4])),
            const SizedBox(width: 16),
            Expanded(flex: 2, child: cells[5]),
          ]),
        );
    return Column(children: [
      row([
        Text('Order #', style: head),
        Text('Date', style: head),
        Text('Customer', style: head),
        Text('Tracking', style: head),
        Text('Total', style: head),
        Text('Status', style: head),
      ]),
      for (final o in orders)
        row([
          Text(o.orderNumber, style: cell.copyWith(fontWeight: FontWeight.w600)),
          Text(Formatters.date(o.orderDate.toLocal()), style: cell),
          Text(o.displayCustomerName, style: cell, maxLines: 1, overflow: TextOverflow.ellipsis),
          Text(o.trackingNumber ?? '—', style: cell, maxLines: 1, overflow: TextOverflow.ellipsis),
          Text(Formatters.currency(o.isShippedOrDelivered ? o.netSale : o.totalAmount), style: cell),
          Align(alignment: Alignment.centerLeft, child: OrderStatusChip(status: o.deliveryStatus)),
        ]),
    ]);
  }
}
