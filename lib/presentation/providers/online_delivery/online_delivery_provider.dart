import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/models/online_order_model.dart';
import '../../../data/local/database/app_database.dart';
import '../../../data/services/online_delivery_service.dart';
import '../../../data/services/online_order_sale_service.dart';
import '../auth/auth_provider.dart';
import '../core/database_provider.dart';
import '../core/supabase_provider.dart';
import '../core/sync_provider.dart';

// ──────────────────────────────────────────────────────────────
// Service provider
// ──────────────────────────────────────────────────────────────
final onlineDeliveryServiceProvider = Provider<OnlineDeliveryService>((ref) {
  final client = ref.watch(supabaseClientProvider);
  return OnlineDeliveryService(client);
});

// ──────────────────────────────────────────────────────────────
// Refresh trigger — bumped after every mutation
// ──────────────────────────────────────────────────────────────
final onlineOrdersRefreshProvider = StateProvider<int>((ref) => 0);

// ──────────────────────────────────────────────────────────────
// Screen-level filter providers (file-scoped via provider)
// ──────────────────────────────────────────────────────────────
final onlineOrderStatusFilterProvider = StateProvider<String?>((ref) => null);
final onlineOrderSearchQueryProvider = StateProvider<String>((ref) => '');

// ──────────────────────────────────────────────────────────────
// Orders list
// ──────────────────────────────────────────────────────────────
final onlineOrdersProvider =
    FutureProvider<List<OnlineOrderModel>>((ref) async {
  ref.watch(onlineOrdersRefreshProvider);
  final service = ref.watch(onlineDeliveryServiceProvider);
  final status = ref.watch(onlineOrderStatusFilterProvider);
  final search = ref.watch(onlineOrderSearchQueryProvider);
  return service.fetchOrders(status: status, search: search);
});

// ──────────────────────────────────────────────────────────────
// Single order detail — family provider
// ──────────────────────────────────────────────────────────────
final onlineOrderDetailProvider =
    FutureProvider.family<OnlineOrderModel?, String>((ref, id) async {
  ref.watch(onlineOrdersRefreshProvider);
  final service = ref.watch(onlineDeliveryServiceProvider);
  return service.fetchOrderById(id);
});

// ──────────────────────────────────────────────────────────────
// Action notifier state
// ──────────────────────────────────────────────────────────────
class OnlineOrderActionState {
  final bool isLoading;
  final bool isSuccess;
  final String? error;
  final Map<String, dynamic>? resultData;

  const OnlineOrderActionState({
    this.isLoading = false,
    this.isSuccess = false,
    this.error,
    this.resultData,
  });

  OnlineOrderActionState copyWith({
    bool? isLoading,
    bool? isSuccess,
    String? error,
    Map<String, dynamic>? resultData,
  }) {
    return OnlineOrderActionState(
      isLoading: isLoading ?? this.isLoading,
      isSuccess: isSuccess ?? this.isSuccess,
      error: error,
      resultData: resultData ?? this.resultData,
    );
  }

  OnlineOrderActionState reset() => const OnlineOrderActionState();
}

// ──────────────────────────────────────────────────────────────
// Action notifier
// ──────────────────────────────────────────────────────────────
class OnlineOrderActionNotifier
    extends StateNotifier<OnlineOrderActionState> {
  final OnlineDeliveryService _service;
  final Ref _ref;

  OnlineOrderActionNotifier(this._service, this._ref)
      : super(const OnlineOrderActionState());

  // Create order
  Future<OnlineOrderModel?> createOrder({
    required String? customerId,
    required String? customerName,
    required String? customerPhone,
    required String customerAddress,
    required double subtotal,
    required double discountAmount,
    required double taxAmount,
    required double totalAmount,
    required double totalCost,
    required double grossProfit,
    required double deliveryFee,
    required bool isPrepaid,
    required double paidAmount,
    required String paymentMethod,
    String? notes,
    String? trackingNumber,
    required List<Map<String, dynamic>> itemsData,
    String orderSource = 'DIRECT',
    String? platformOrderRef,
    DateTime? shipByDate,
    String deliveryPaidBy = 'CUSTOMER',
    double shopDeliveryCost = 0,
  }) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final userId =
          _ref.read(authNotifierProvider).user?.id ?? '';
      final order = await _service.createOrder(
        customerId: customerId,
        customerName: customerName,
        customerPhone: customerPhone,
        customerAddress: customerAddress,
        subtotal: subtotal,
        discountAmount: discountAmount,
        taxAmount: taxAmount,
        totalAmount: totalAmount,
        totalCost: totalCost,
        grossProfit: grossProfit,
        deliveryFee: deliveryFee,
        isPrepaid: isPrepaid,
        paidAmount: paidAmount,
        paymentMethod: paymentMethod,
        notes: notes,
        trackingNumber: trackingNumber,
        createdBy: userId,
        itemsData: itemsData,
        orderSource: orderSource,
        platformOrderRef: platformOrderRef,
        shipByDate: shipByDate,
        deliveryPaidBy: deliveryPaidBy,
        shopDeliveryCost: shopDeliveryCost,
      );
      _ref.read(onlineOrdersRefreshProvider.notifier).state++;
      state = state.copyWith(isLoading: false, isSuccess: true);
      return order;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      return null;
    }
  }

  // Update status (simple transitions)
  Future<void> updateStatus(String orderId, String newStatus) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      await _service.updateOrderStatus(orderId, newStatus);
      _ref.read(onlineOrdersRefreshProvider.notifier).state++;
      state = state.copyWith(isLoading: false, isSuccess: true);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  // Save courier tracking number
  Future<bool> updateTrackingNumber(String orderId, String? trackingNumber) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      await _service.updateTrackingNumber(orderId, trackingNumber);
      _ref.read(onlineOrdersRefreshProvider.notifier).state++;
      state = state.copyWith(isLoading: false);
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      return false;
    }
  }

  // Assign serials
  Future<void> assignSerials(
    String orderId,
    String itemId,
    List<Map<String, String>> serials,
  ) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      await _service.assignSerials(orderId, itemId, serials);
      _ref.read(onlineOrdersRefreshProvider.notifier).state++;
      state = state.copyWith(isLoading: false, isSuccess: true);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  // Mark as Shipped.
  // 1. Record the order as a normal POS sale on this computer — deducts
  //    stock, marks serials SOLD, adds the payment, shows in sales + reports.
  // 2. Push it to Supabase with the normal sync.
  // 3. Link the sale to the order and mark it SHIPPED on the server.
  // Safe to retry: the sale id is fixed per order, so a second press after a
  // failure reuses the same sale instead of selling the stock twice.
  Future<void> markShipped(String orderId) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final userId = _ref.read(authNotifierProvider).user?.id ?? '';
      final order = await _service.fetchOrderById(orderId);
      if (order == null) throw const OnlineOrderSaleException('Order not found.');

      final db = _ref.read(databaseProvider);
      final sale = await OnlineOrderSaleService(db).recordSale(order, userId: userId);

      await _pushUntilSynced(db, sale.id);

      // Free delivery: what the shop pays the courier is an expense. Fixed id,
      // so pressing "Ship" again after a failure does not add it twice.
      await OnlineOrderAccountingService(db).recordShopDeliveryCost(order, userId: userId);

      final result = await _service.linkSale(orderId, sale.id, userId);
      _ref.read(onlineOrdersRefreshProvider.notifier).state++;
      state = state.copyWith(
          isLoading: false,
          isSuccess: true,
          resultData: {...result, 'invoice_number': sale.invoiceNumber});
    } catch (e) {
      _ref.read(onlineOrdersRefreshProvider.notifier).state++;
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  /// Pushes local changes until [saleId] has reached Supabase.
  Future<void> _pushUntilSynced(AppDatabase db, String saleId) async {
    final sync = _ref.read(syncProvider.notifier);
    for (var attempt = 0; attempt < 10; attempt++) {
      final sale = await db.salesDao.getSaleById(saleId);
      if (sale?.syncStatus == 'SYNCED') return;
      final result = await sync.pushChanges();
      if (!result.success && result.errors.any((e) => e.contains('internet'))) break;
      final after = await db.salesDao.getSaleById(saleId);
      if (after?.syncStatus == 'SYNCED') return;
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    final sale = await db.salesDao.getSaleById(saleId);
    throw OnlineOrderSaleException(
        'Sale ${sale?.invoiceNumber ?? ''} is saved on this computer (stock already '
        'deducted) but could not be uploaded. Check the internet and press '
        '"Mark as Shipped" again — it will not sell the items twice.');
  }

  // Mark as Delivered (calls RPC)
  Future<void> markDelivered(String orderId) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final userId =
          _ref.read(authNotifierProvider).user?.id ?? '';
      final result = await _service.markDelivered(orderId, userId);
      _ref.read(onlineOrdersRefreshProvider.notifier).state++;
      state = state.copyWith(
          isLoading: false, isSuccess: true, resultData: result);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  // Payout received from Daraz / the courier. Fees (expected − received)
  // are recorded as an expense on this computer.
  Future<void> markSettled(String orderId, double receivedAmount) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final userId = _ref.read(authNotifierProvider).user?.id ?? '';
      final order = await _service.fetchOrderById(orderId);
      if (order == null) throw const OnlineOrderSaleException('Order not found.');
      final db = _ref.read(databaseProvider);
      final fees = await OnlineOrderAccountingService(db)
          .recordSettlement(order, receivedAmount, userId: userId);
      await _service.markSettled(orderId, receivedAmount: receivedAmount, fees: fees);
      _ref.read(onlineOrdersRefreshProvider.notifier).state++;
      state = state.copyWith(
          isLoading: false, isSuccess: true, resultData: {'message': 'Payout recorded.'});
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  // Penalty (late shipping, cancellation…): expense on this computer, and
  // added to the order so the expected payout goes down by the same amount.
  Future<void> addPenalty(String orderId,
      {required double amount, required String reason, String? note}) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final userId = _ref.read(authNotifierProvider).user?.id ?? '';
      final order = await _service.fetchOrderById(orderId);
      if (order == null) throw const OnlineOrderSaleException('Order not found.');
      final db = _ref.read(databaseProvider);
      final accounting = OnlineOrderAccountingService(db);
      // Check the sale is here before touching the server, then server first:
      // if it fails, nothing is recorded and the user can simply retry.
      await accounting.penaltySaleId(order);
      await _service.addPenalty(orderId, amount);
      await accounting.recordPenalty(order,
          amount: amount, reason: reason, note: note, userId: userId);
      try {
        await _ref.read(syncProvider.notifier).pushChanges();
      } catch (_) {}
      _ref.read(onlineOrdersRefreshProvider.notifier).state++;
      state = state.copyWith(
          isLoading: false, isSuccess: true, resultData: {'message': 'Penalty recorded.'});
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  // Returned / failed delivery: stock and serials go back in, the payment is
  // reversed, and the penalty / return shipping is recorded as an expense.
  Future<void> returnOrder(String orderId,
      {required double returnCost, String? reason}) async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final userId = _ref.read(authNotifierProvider).user?.id ?? '';
      final order = await _service.fetchOrderById(orderId);
      if (order == null) throw const OnlineOrderSaleException('Order not found.');
      final db = _ref.read(databaseProvider);
      await OnlineOrderAccountingService(db)
          .returnOrder(order, cost: returnCost, reason: reason, userId: userId);
      await _service.markReturned(orderId, returnCost: returnCost, reason: reason);
      // Upload the returned sale and the expense now; ignore failures, the
      // normal sync will retry.
      try {
        await _ref.read(syncProvider.notifier).pushChanges();
      } catch (_) {}
      _ref.read(onlineOrdersRefreshProvider.notifier).state++;
      state = state.copyWith(
          isLoading: false,
          isSuccess: true,
          resultData: {'message': 'Order returned. Items are back in stock.'});
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  void reset() {
    state = const OnlineOrderActionState();
  }
}

// ──────────────────────────────────────────────────────────────
// Past returned / cancelled orders for a customer, keyed by
// "customerId|phone". Used to warn before taking a COD order.
// ──────────────────────────────────────────────────────────────
final customerProblemOrdersProvider =
    FutureProvider.family<List<OnlineOrderModel>, String>((ref, key) async {
  final parts = key.split('|');
  final customerId = parts.isNotEmpty && parts[0].isNotEmpty ? parts[0] : null;
  final phone = parts.length > 1 ? parts[1] : null;
  return ref
      .watch(onlineDeliveryServiceProvider)
      .fetchProblemOrders(customerId: customerId, phone: phone);
});

final onlineOrderActionProvider = StateNotifierProvider<
    OnlineOrderActionNotifier, OnlineOrderActionState>((ref) {
  final service = ref.watch(onlineDeliveryServiceProvider);
  return OnlineOrderActionNotifier(service, ref);
});
