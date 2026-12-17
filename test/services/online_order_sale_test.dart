import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cp_pos/core/enums/payment_method.dart';
import 'package:cp_pos/data/local/database/app_database.dart';
import 'package:cp_pos/data/models/online_order_model.dart';
import 'package:cp_pos/data/services/online_delivery_service.dart';
import 'package:cp_pos/data/services/online_order_sale_service.dart';

OnlineOrderItemModel _item(String productId,
        {int qty = 1,
        double price = 1000,
        double cost = 600,
        double discount = 0,
        bool serial = false,
        List<String> serialIds = const []}) =>
    OnlineOrderItemModel(
      id: 'item-$productId',
      onlineOrderId: 'order-1',
      productId: productId,
      productName: 'Product $productId',
      requiresSerial: serial,
      quantity: qty,
      unitPrice: price,
      unitCost: cost,
      discountAmount: discount,
      totalPrice: price * qty - discount,
      totalCost: cost * qty,
      profit: price * qty - discount - cost * qty,
      createdAt: DateTime.now(),
      serials: [
        for (final s in serialIds)
          OnlineOrderSerialModel(
            id: 'oos-$s',
            onlineOrderItemId: 'item-$productId',
            serialNumberId: s,
            serialNumber: 'SN-$s',
            unitCost: cost,
            createdAt: DateTime.now(),
          ),
      ],
    );

OnlineOrderModel _order(List<OnlineOrderItemModel> items,
    {double deliveryFee = 0,
    String paymentMethod = 'CASH',
    String? customerId,
    String status = 'PACKED',
    String source = 'DIRECT',
    String deliveryPaidBy = 'CUSTOMER',
    double shopDeliveryCost = 0}) {
  final subtotal = items.fold<double>(0, (s, i) => s + i.totalPrice);
  return OnlineOrderModel(
    id: 'order-1',
    orderNumber: 'ORD-2026-0001',
    customerId: customerId,
    customerName: 'Nimal',
    customerPhone: '0771234567',
    customerAddress: 'Colombo',
    orderDate: DateTime.now(),
    deliveryStatus: status,
    subtotal: subtotal,
    discountAmount: 0,
    taxAmount: 0,
    totalAmount: subtotal + deliveryFee,
    totalCost: items.fold<double>(0, (s, i) => s + i.totalCost),
    grossProfit: 0,
    deliveryFee: deliveryFee,
    isPrepaid: false,
    paidAmount: 0,
    paymentMethod: paymentMethod,
    stockDeducted: false,
    salesCreated: false,
    createdAt: DateTime.now(),
    orderSource: source,
    deliveryPaidBy: deliveryPaidBy,
    shopDeliveryCost: shopDeliveryCost,
    platformOrderRef: source == 'DARAZ' ? 'DZ-555' : null,
    items: items,
  );
}

Future<AppDatabase> _db() async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  await db.into(db.products).insert(ProductsCompanion.insert(id: 'p1', code: 'P1', name: 'Mouse'));
  await db.into(db.inventory).insert(InventoryCompanion.insert(
      id: 'i1', productId: 'p1', quantityOnHand: const Value(10), totalCost: const Value(6000)));
  await db.into(db.products).insert(ProductsCompanion.insert(
      id: 'lap', code: 'LAP', name: 'Laptop', requiresSerial: const Value(true)));
  await db.into(db.inventory).insert(InventoryCompanion.insert(
      id: 'i2', productId: 'lap', quantityOnHand: const Value(2), totalCost: const Value(200000)));
  for (final s in ['s1', 's2']) {
    await db.into(db.serialNumbers).insert(SerialNumbersCompanion.insert(
        id: s, serialNumber: 'SN-$s', productId: 'lap', unitCost: const Value(100000)));
  }
  return db;
}

void main() {
  final today = DateTime.now();
  final from = today.subtract(const Duration(days: 1));

  test('shipping an online order deducts stock and adds a sale to sales and reports', () async {
    final db = await _db();
    final order = _order([_item('p1', qty: 3, price: 1000, cost: 600)],
        deliveryFee: 350, paymentMethod: 'BANK');

    final sale = await OnlineOrderSaleService(db).recordSale(order, userId: 'u1');

    // Stock
    final inv = await db.inventoryDao.getInventoryByProductId('p1');
    expect(inv!.quantityOnHand, 7);
    expect(inv.syncStatus, 'PENDING'); // will be pushed by sync

    // Sale
    expect(sale.id, order.id);
    expect(sale.totalAmount, 3350); // 3 x 1000 + 350 delivery
    expect(sale.paidAmount, 3350);
    expect(sale.status, 'COMPLETED');
    expect(sale.notes, contains('ORD-2026-0001'));
    expect(sale.syncStatus, 'PENDING');

    final detail = (await db.salesDao.getSaleDetail(sale.id))!;
    expect(detail.items.map((i) => i.productName), containsAll(['Mouse', 'Delivery fee']));

    // Payment, with the order's payment method
    final pays = await db.salesDao.getSalePayments(sale.id);
    expect(pays.single.amount, 3350);
    expect(pays.single.paymentMethod, 'BANK_TRANSFER');
    expect(pays.single.referenceNumber, 'ORD-2026-0001');

    // Reports and sales history
    final summary = await db.salesDao.getSalesSummary(from, today);
    expect(summary.totalSales, 1);
    expect(summary.totalRevenue, 3350);
    expect(summary.totalCost, 1800);
    final history = await db.salesDao.getSalesHistory(startDate: from, endDate: today);
    expect(history.map((h) => h.sale.id), contains(order.id));

    await db.close();
  });

  test('shipping twice never sells the stock twice', () async {
    final db = await _db();
    final order = _order([_item('p1', qty: 2)]);
    final svc = OnlineOrderSaleService(db);

    final a = await svc.recordSale(order);
    final b = await svc.recordSale(order);

    expect(b.id, a.id);
    expect(b.invoiceNumber, a.invoiceNumber);
    expect((await db.inventoryDao.getInventoryByProductId('p1'))!.quantityOnHand, 8);
    expect((await db.salesDao.getSalesSummary(from, today)).totalSales, 1);
    await db.close();
  });

  test('serialized items mark their serials SOLD and link them to the sale', () async {
    final db = await _db();
    final order = _order([
      _item('lap', qty: 1, price: 150000, cost: 100000, serial: true, serialIds: ['s1'])
    ]);

    final sale = await OnlineOrderSaleService(db).recordSale(order);

    final s1 = await (db.select(db.serialNumbers)..where((t) => t.id.equals('s1'))).getSingle();
    final s2 = await (db.select(db.serialNumbers)..where((t) => t.id.equals('s2'))).getSingle();
    expect(s1.status, 'SOLD');
    expect(s1.saleId, sale.id);
    expect(s2.status, 'IN_STOCK');
    expect((await db.inventoryDao.getInventoryByProductId('lap'))!.quantityOnHand, 1);

    final saleSerials = await db.select(db.saleSerials).get();
    expect(saleSerials.single.serialNumberId, 's1');
    await db.close();
  });

  test('a serial that is no longer in stock blocks shipping and changes nothing', () async {
    final db = await _db();
    await (db.update(db.serialNumbers)..where((t) => t.id.equals('s1')))
        .write(const SerialNumbersCompanion(status: Value('SOLD')));
    final order = _order([
      _item('p1', qty: 1),
      _item('lap', qty: 1, serial: true, serialIds: ['s1']),
    ]);

    await expectLater(OnlineOrderSaleService(db).recordSale(order),
        throwsA(isA<OnlineOrderSaleException>()));

    expect((await db.inventoryDao.getInventoryByProductId('p1'))!.quantityOnHand, 10);
    expect((await db.salesDao.getSalesSummary(from, today)).totalSales, 0);
    await db.close();
  });

  test('missing serials or unknown products are refused', () async {
    final db = await _db();
    final svc = OnlineOrderSaleService(db);

    await expectLater(svc.recordSale(_order([_item('lap', qty: 2, serial: true, serialIds: ['s1'])])),
        throwsA(isA<OnlineOrderSaleException>()));
    await expectLater(svc.recordSale(_order([_item('ghost')])),
        throwsA(isA<OnlineOrderSaleException>()));
    await expectLater(svc.recordSale(_order([])), throwsA(isA<OnlineOrderSaleException>()));
    expect((await db.salesDao.getSalesSummary(from, today)).totalSales, 0);
    await db.close();
  });

  test('a customer this computer does not have yet is left off instead of failing', () async {
    final db = await _db();
    final sale = await OnlineOrderSaleService(db)
        .recordSale(_order([_item('p1')], customerId: 'unknown-customer'));
    expect(sale.customerId, null);
    await db.close();

    final db2 = await _db();
    await db2.into(db2.customers).insert(CustomersCompanion.insert(id: 'c1', code: 'C1', name: 'Nimal'));
    final sale2 = await OnlineOrderSaleService(db2).recordSale(_order([_item('p1')], customerId: 'c1'));
    expect(sale2.customerId, 'c1');
    await db2.close();
  });

  test('payment method codes map to POS methods', () {
    expect(OnlineOrderSaleService.paymentMethodFor('CASH').code, 'CASH');
    expect(OnlineOrderSaleService.paymentMethodFor('CARD').code, 'CARD');
    expect(OnlineOrderSaleService.paymentMethodFor('BANK').code, 'BANK_TRANSFER');
    expect(OnlineOrderSaleService.paymentMethodFor('COD').code, 'CASH');
    expect(OnlineOrderSaleService.paymentMethodFor('DARAZ').code, 'BANK_TRANSFER');
  });

  group('delivery cost, payouts and returns', () {
    Future<List<Expense>> expenses(AppDatabase db) => db.expenseDao.getAllExpenses();

    test('free delivery: customer is not charged, shop cost is one expense', () async {
      final db = await _db();
      final order = _order([_item('p1', qty: 1, price: 1000)],
          deliveryFee: 350, deliveryPaidBy: 'SHOP', shopDeliveryCost: 400);

      final sale = await OnlineOrderSaleService(db).recordSale(order);
      expect(sale.totalAmount, 1000); // no delivery line on the bill

      final acc = OnlineOrderAccountingService(db);
      await acc.recordShopDeliveryCost(order);
      await acc.recordShopDeliveryCost(order); // retry
      final e = await expenses(db);
      expect(e.single.amount, 400);
      expect(e.single.category, 'ONLINE_DELIVERY');

      // Customer pays delivery: no expense
      final db2 = await _db();
      expect(await OnlineOrderAccountingService(db2)
          .recordShopDeliveryCost(_order([_item('p1')], deliveryFee: 350)), isNull);
      expect(await expenses(db2), isEmpty);
      await db.close();
      await db2.close();
    });

    test('a Daraz payout records what Daraz kept as fees, once', () async {
      final db = await _db();
      final order = _order([_item('p1', qty: 2, price: 5000)], source: 'DARAZ');
      final acc = OnlineOrderAccountingService(db);

      expect(await acc.recordSettlement(order, 8650), 1350);
      await acc.recordSettlement(order, 8650);
      final e = await expenses(db);
      expect(e.single.amount, 1350);
      expect(e.single.category, 'ONLINE_FEES');
      expect(e.single.referenceNumber, contains('DZ-555'));

      // Full amount received: no fee expense
      final db2 = await _db();
      expect(await OnlineOrderAccountingService(db2).recordSettlement(order, 10000), 0);
      expect(await expenses(db2), isEmpty);
      await db.close();
      await db2.close();
    });

    test('returning a shipped order puts stock and serials back and records the penalty', () async {
      final db = await _db();
      final packed = _order([
        _item('p1', qty: 2, price: 1000, cost: 600),
        _item('lap', qty: 1, price: 150000, cost: 100000, serial: true, serialIds: ['s1']),
      ], paymentMethod: 'COD', source: 'DARAZ');
      await OnlineOrderSaleService(db).recordSale(packed);
      expect((await db.inventoryDao.getInventoryByProductId('p1'))!.quantityOnHand, 8);

      final shipped = _order(packed.items, paymentMethod: 'COD', source: 'DARAZ', status: 'SHIPPED');
      final acc = OnlineOrderAccountingService(db);
      await acc.returnOrder(shipped, cost: 750, reason: 'Customer refused');
      await acc.returnOrder(shipped, cost: 750, reason: 'Customer refused'); // retry

      expect((await db.inventoryDao.getInventoryByProductId('p1'))!.quantityOnHand, 10);
      expect((await db.inventoryDao.getInventoryByProductId('lap'))!.quantityOnHand, 2);
      final s1 = await (db.select(db.serialNumbers)..where((t) => t.id.equals('s1'))).getSingle();
      expect(s1.status, 'IN_STOCK');

      final sale = (await db.salesDao.getSaleById(packed.id))!;
      expect(sale.status, 'RETURNED');
      expect((await db.salesDao.getSalesSummary(from, today)).totalRevenue, 0);

      final e = await expenses(db);
      expect(e.single.amount, 750);
      expect(e.single.category, 'ONLINE_RETURNS');
      await db.close();
    });

    test('an order that was never shipped cannot be returned', () async {
      final db = await _db();
      await expectLater(
          OnlineOrderAccountingService(db).returnOrder(_order([_item('p1')]), cost: 0),
          throwsA(isA<OnlineOrderSaleException>()));
      await expectLater(
          OnlineOrderAccountingService(db)
              .returnOrder(_order([_item('p1')], status: 'DELIVERED'), cost: 0),
          throwsA(isA<OnlineOrderSaleException>())); // sale not on this computer
      await db.close();
    });

    test('a penalty on an order with no sale is an expense and is not counted again as a payout fee', () async {
      final db = await _db();
      final acc = OnlineOrderAccountingService(db);
      final order = _order([_item('p1', qty: 2, price: 5000)], source: 'DARAZ');

      await acc.recordPenalty(order, amount: 500, reason: 'Late shipping');
      final e = await expenses(db);
      expect(e.single.amount, 500);
      expect(e.single.category, 'ONLINE_RETURNS');
      expect(e.single.description, contains('Late shipping'));

      // Daraz pays 10000 - 500 penalty - 1350 commission = 8150
      final penalised = OnlineOrderModel.fromMap({
        ...order.toMap(),
        'penalty_amount': 500.0,
      });
      expect(penalised.expectedPayout, 9500);
      expect(await acc.recordSettlement(penalised, 8150), 1350);
      final all = await expenses(db);
      expect(all.map((x) => x.amount), unorderedEquals([500, 1350]));
      await db.close();
    });

    test('a penalty on a shipped order is taken off its sale, not added as an expense', () async {
      final db = await _db();
      final packed = _order([_item('p1', qty: 2, price: 5000, cost: 3000)], source: 'DARAZ');
      await OnlineOrderSaleService(db).recordSale(packed);
      final shipped = _order(packed.items, source: 'DARAZ', status: 'SHIPPED');

      final acc = OnlineOrderAccountingService(db);
      await acc.recordPenalty(shipped, amount: 500, reason: 'Late shipping');
      await acc.recordPenalty(shipped, amount: 200, reason: 'Late shipping');

      final sale = (await db.salesDao.getSaleById(packed.id))!;
      expect(sale.totalAmount, 9300);
      expect(sale.grossProfit, 3300);
      expect(sale.paidAmount, 9300);
      expect(sale.notes, contains('PENALTY -500.00: Late shipping'));
      expect(sale.syncStatus, 'PENDING');
      final summary = await db.salesDao.getSalesSummary(from, today);
      expect(summary.totalRevenue, 9300);
      expect(summary.totalProfit, 3300);
      expect(summary.laborIncome, 0);
      final pays = await db.salesDao.getSalePayments(packed.id);
      expect(pays.map((p) => p.amount), unorderedEquals([10000, -500, -200]));
      expect(await expenses(db), isEmpty);

      // Returned later: the sale drops out, the penalties stay as an expense.
      final penalised = OnlineOrderModel.fromMap({...shipped.toMap(), 'penalty_amount': 700.0});
      await acc.returnOrder(penalised, cost: 0);
      expect((await db.salesDao.getSalesSummary(from, today)).totalRevenue, 0);
      expect((await expenses(db)).single.amount, 700);
      await db.close();
    });

    test('a penalty on a shipped order not synced here yet is refused', () async {
      final db = await _db();
      await expectLater(
          OnlineOrderAccountingService(db).recordPenalty(
              _order([_item('p1')], status: 'SHIPPED'), amount: 100, reason: 'Late shipping'),
          throwsA(isA<OnlineOrderSaleException>()));
      expect(await expenses(db), isEmpty);
      await db.close();
    });

    test('Daraz and COD orders wait for a payout, others do not', () {
      String st(String src, String pm) =>
          OnlineDeliveryService.settlementStatusFor(orderSource: src, paymentMethod: pm);
      expect(st('DARAZ', 'DARAZ'), 'PENDING');
      expect(st('DIRECT', 'COD'), 'PENDING');
      expect(st('DIRECT', 'CASH'), 'NONE');
      expect(st('DIRECT', 'BANK'), 'NONE');
    });
  });
}
