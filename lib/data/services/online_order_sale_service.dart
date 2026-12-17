import '../../core/enums/payment_method.dart';
import '../local/daos/sales_dao.dart';
import '../local/tables/expenses_table.dart';
import '../local/database/app_database.dart';
import '../models/online_order_model.dart';

/// Records a shipped online order as a normal POS sale in the local database.
///
/// Going through [SalesDao.createSale] means an online order is handled exactly
/// like a counter sale: stock is deducted, serials are marked SOLD, a payment is
/// recorded, and the sale shows up in sales history and every report. The sale
/// then reaches Supabase through the normal sync push.
class OnlineOrderSaleService {
  final AppDatabase db;

  OnlineOrderSaleService(this.db);

  static const deliveryFeeLabel = 'Delivery fee';

  /// The sale id for an order. It is fixed (the order's own id) so pressing
  /// "Ship" again after a failure reuses the same sale instead of selling twice.
  static String saleIdFor(OnlineOrderModel order) => order.linkedSaleId ?? order.id;

  /// Order payment method codes → POS payment methods.
  static PaymentMethod paymentMethodFor(String code) {
    switch (code.toUpperCase()) {
      case 'CARD':
        return PaymentMethod.card;
      case 'BANK':
      case 'BANK_TRANSFER':
        return PaymentMethod.bankTransfer;
      case 'CHEQUE':
        return PaymentMethod.cheque;
      case 'DARAZ': // Daraz pays out to the bank account
        return PaymentMethod.bankTransfer;
      default: // CASH, COD (courier hands over cash)
        return PaymentMethod.cash;
    }
  }

  /// Cart lines for the order: one per item, plus the delivery fee as a
  /// service charge (revenue with no stock and no cost).
  static List<CartItem> buildCartItems(OnlineOrderModel order) {
    final lines = <CartItem>[
      for (final item in order.items)
        CartItem(
          productId: item.productId,
          productName: item.productName ?? item.productId,
          quantity: item.quantity,
          unitPrice: item.unitPrice,
          unitCost: item.unitCost,
          discountAmount: item.discountAmount,
          serialNumbers: item.requiresSerial
              ? item.serials.map((s) => s.serialNumberId).toList()
              : null,
          customerId: order.customerId,
        ),
    ];
    if (order.deliveryFee > 0 && !order.shopPaysDelivery) {
      lines.add(CartItem(
        productId: serviceChargeId(deliveryFeeLabel),
        productName: deliveryFeeLabel,
        quantity: 1,
        unitPrice: order.deliveryFee,
        unitCost: 0,
      ));
    }
    return lines;
  }

  /// Creates the local sale for [order], or returns it if it already exists.
  /// Throws a readable [OnlineOrderSaleException] if the order can't be sold.
  Future<Sale> recordSale(OnlineOrderModel order, {String? userId}) async {
    final saleId = saleIdFor(order);
    final existing = await db.salesDao.getSaleById(saleId);
    if (existing != null) return existing;

    await _validate(order);

    // Only link the customer if this device knows it (local foreign key).
    String? customerId = order.customerId;
    if (customerId != null) {
      final c = await (db.select(db.customers)..where((t) => t.id.equals(customerId!)))
          .getSingleOrNull();
      if (c == null) customerId = null;
    }

    final cart = buildCartItems(order);
    final itemsTotal = cart.fold<double>(0, (sum, c) => sum + c.totalPrice);
    final total = itemsTotal - order.discountAmount + order.taxAmount;

    return db.salesDao.createSale(
      saleId: saleId,
      cartItems: cart,
      customerId: customerId,
      discountAmount: order.discountAmount,
      taxAmount: order.taxAmount,
      payments: [
        PaymentEntry(
          method: paymentMethodFor(order.paymentMethod),
          amount: total,
          reference: order.orderNumber,
        ),
      ],
      notes: _notes(order),
      createdBy: userId,
    );
  }

  Future<void> _validate(OnlineOrderModel order) async {
    if (order.items.isEmpty) {
      throw const OnlineOrderSaleException('This order has no items.');
    }
    for (final item in order.items) {
      final name = item.productName ?? item.productId;
      final product = await (db.select(db.products)..where((t) => t.id.equals(item.productId)))
          .getSingleOrNull();
      if (product == null) {
        throw OnlineOrderSaleException(
            '"$name" is not on this computer yet. Sync, then ship again.');
      }
      if (!item.requiresSerial) continue;

      if (item.serials.length != item.quantity) {
        throw OnlineOrderSaleException(
            '"$name" needs ${item.quantity} serial number(s), ${item.serials.length} assigned.');
      }
      for (final s in item.serials) {
        final serial = await (db.select(db.serialNumbers)
              ..where((t) => t.id.equals(s.serialNumberId)))
            .getSingleOrNull();
        if (serial == null) {
          throw OnlineOrderSaleException(
              'Serial ${s.serialNumber} is not on this computer yet. Sync, then ship again.');
        }
        if (serial.status != 'IN_STOCK') {
          throw OnlineOrderSaleException(
              'Serial ${s.serialNumber} is ${serial.status}, not in stock. Assign another serial.');
        }
      }
    }
  }

  static String _notes(OnlineOrderModel order) {
    final who = [order.customerName, order.customerPhone]
        .where((s) => s != null && s.trim().isNotEmpty)
        .join(' ');
    final parts = [
      'Online order ${order.orderNumber}',
      if (who.isNotEmpty) who,
      if (order.notes != null && order.notes!.trim().isNotEmpty) order.notes!.trim(),
    ];
    return parts.join(' · ');
  }
}

/// The money side of an online order that is not part of the sale itself:
/// delivery the shop pays for, fees kept by Daraz or the courier, and returns.
/// Each cost is an expense with a fixed id per order, so pressing a button
/// again never records it twice.
class OnlineOrderAccountingService {
  final AppDatabase db;

  OnlineOrderAccountingService(this.db);

  static String deliveryExpenseId(String orderId) => '$orderId:delivery';
  static String feesExpenseId(String orderId) => '$orderId:fees';
  static String returnExpenseId(String orderId) => '$orderId:return';

  static String _ref(OnlineOrderModel o) => [
        o.orderNumber,
        if (o.platformOrderRef != null && o.platformOrderRef!.isNotEmpty) o.platformOrderRef!,
      ].join(' / ');

  /// Delivery the shop pays the courier for (free delivery to the customer).
  Future<Expense?> recordShopDeliveryCost(OnlineOrderModel order, {String? userId}) async {
    if (!order.shopPaysDelivery || order.shopDeliveryCost <= 0.009) return null;
    return db.expenseDao.createExpense(
      expenseId: deliveryExpenseId(order.id),
      category: ExpenseCategory.onlineDelivery.code,
      description: 'Delivery for online order ${order.orderNumber}',
      amount: order.shopDeliveryCost,
      expenseDate: DateTime.now(),
      referenceNumber: _ref(order),
      vendor: order.isDaraz ? 'Daraz' : 'Courier',
      createdBy: userId,
    );
  }

  static const penaltyReasons = [
    'Late shipping',
    'Seller cancellation / out of stock',
    'Wrong or damaged item claim',
    'Failed delivery / return',
    'Other',
  ];

  /// Where a penalty will go: the order's sale if it is on this computer and
  /// not returned, otherwise an expense. Throws if the sale should exist but
  /// has not synced to this computer yet. Call before changing the server.
  Future<String?> penaltySaleId(OnlineOrderModel order) async {
    if (!order.isShippedOrDelivered) return null; // not sold (or returned/cancelled)
    final saleId = OnlineOrderSaleService.saleIdFor(order);
    final sale = await db.salesDao.getSaleById(saleId);
    if (sale == null) {
      throw const OnlineOrderSaleException(
          'The sale for this order is not on this computer yet. Sync, then try again.');
    }
    return sale.status == 'RETURNED' ? null : saleId;
  }

  /// A penalty charged on an order (by Daraz or the courier). Taken off the
  /// order's sale when it has one (lower sales and profit); otherwise, e.g. a
  /// cancelled order, it is recorded as an expense.
  Future<void> recordPenalty(OnlineOrderModel order,
      {required double amount, required String reason, String? note, String? userId}) async {
    final saleId = await penaltySaleId(order);
    if (saleId != null) {
      await db.salesDao.deductPenalty(
        saleId: saleId,
        amount: amount,
        reason: '$reason${note != null && note.isNotEmpty ? ' ($note)' : ''}',
        method: OnlineOrderSaleService.paymentMethodFor(order.paymentMethod),
        by: userId,
      );
      return;
    }
    await db.expenseDao.createExpense(
      category: ExpenseCategory.onlineReturns.code,
      description: '$reason penalty on ${order.orderNumber}',
      amount: amount,
      expenseDate: DateTime.now(),
      referenceNumber: _ref(order),
      vendor: order.isDaraz ? 'Daraz' : 'Courier',
      notes: note,
      createdBy: userId,
    );
  }

  /// Fees kept back from a payout: what we expected minus what arrived.
  static double feesFor(OnlineOrderModel order, double received) {
    final fees = order.expectedPayout - received;
    return fees > 0.009 ? double.parse(fees.toStringAsFixed(2)) : 0;
  }

  /// Records the fees on a COD / Daraz payout as an expense. Returns the fees.
  Future<double> recordSettlement(OnlineOrderModel order, double received,
      {String? userId}) async {
    final fees = feesFor(order, received);
    if (fees > 0) {
      await db.expenseDao.createExpense(
        expenseId: feesExpenseId(order.id),
        category: ExpenseCategory.onlineFees.code,
        description: '${order.isDaraz ? 'Daraz' : 'COD'} fees on ${order.orderNumber}',
        amount: fees,
        expenseDate: DateTime.now(),
        referenceNumber: _ref(order),
        vendor: order.isDaraz ? 'Daraz' : 'Courier',
        notes: 'Expected ${order.expectedPayout.toStringAsFixed(2)}, '
            'received ${received.toStringAsFixed(2)}',
        createdBy: userId,
      );
    }
    return fees;
  }

  /// Returns a shipped order: the POS sale is returned (stock and serials go
  /// back in, the payment is reversed) and the penalty / return shipping is
  /// recorded as an expense.
  Future<void> returnOrder(OnlineOrderModel order,
      {required double cost, String? reason, String? userId}) async {
    if (!order.isShippedOrDelivered) {
      throw const OnlineOrderSaleException(
          'Only shipped or delivered orders can be returned. Cancel it instead.');
    }
    final saleId = OnlineOrderSaleService.saleIdFor(order);
    final sale = await db.salesDao.getSaleById(saleId);
    if (sale == null) {
      throw const OnlineOrderSaleException(
          'The sale for this order is not on this computer yet. Sync, then try again.');
    }
    if (sale.status != 'RETURNED') {
      // Penalties were taken off this sale; returning it removes the sale from
      // the figures, so keep those penalties as an expense instead.
      if (order.penaltyAmount > 0.009) {
        await db.expenseDao.createExpense(
          expenseId: '${order.id}:penalties',
          category: ExpenseCategory.onlineReturns.code,
          description: 'Penalties on returned order ${order.orderNumber}',
          amount: order.penaltyAmount,
          expenseDate: DateTime.now(),
          referenceNumber: _ref(order),
          vendor: order.isDaraz ? 'Daraz' : 'Courier',
          createdBy: userId,
        );
      }
      await db.salesDao.returnSale(
        saleId: saleId,
        refundMethod: OnlineOrderSaleService.paymentMethodFor(order.paymentMethod),
        reason: 'Online order ${order.orderNumber} returned'
            '${reason != null && reason.trim().isNotEmpty ? ': ${reason.trim()}' : ''}',
        returnedBy: userId,
      );
    }
    if (cost > 0.009) {
      await db.expenseDao.createExpense(
        expenseId: returnExpenseId(order.id),
        category: ExpenseCategory.onlineReturns.code,
        description: 'Return of online order ${order.orderNumber}',
        amount: cost,
        expenseDate: DateTime.now(),
        referenceNumber: _ref(order),
        vendor: order.isDaraz ? 'Daraz' : 'Courier',
        notes: reason,
        createdBy: userId,
      );
    }
  }
}

class OnlineOrderSaleException implements Exception {
  final String message;
  const OnlineOrderSaleException(this.message);
  @override
  String toString() => message;
}
