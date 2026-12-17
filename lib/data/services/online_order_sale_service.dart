import '../../core/enums/payment_method.dart';
import '../local/daos/sales_dao.dart';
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
      default:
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
    if (order.deliveryFee > 0) {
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

class OnlineOrderSaleException implements Exception {
  final String message;
  const OnlineOrderSaleException(this.message);
  @override
  String toString() => message;
}
