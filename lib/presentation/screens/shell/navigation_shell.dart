import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:url_launcher/url_launcher.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/enums/user_role.dart';
import '../../../services/update/update_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../providers/auth/auth_provider.dart';
import '../../providers/core/connectivity_provider.dart';
import '../dashboard/dashboard_screen.dart';
import '../products/products_screen.dart';
import '../customers/customers_screen.dart';
import '../suppliers/suppliers_screen.dart';
import '../inventory/inventory_screen.dart';
import '../pos/pos_screen.dart';
import '../purchasing/purchase_orders_screen.dart';
import '../purchasing/grn_screen.dart';
import '../quotations/quotations_screen.dart';
import '../credits/credits_screen.dart';
import '../online_delivery/online_orders_screen.dart';
import '../repairs/repairs_screen.dart';
import '../reports/reports_screen.dart';
import '../settings/settings_screen.dart';
import '../expenses/expenses_screen.dart';
import '../losses/stock_losses_screen.dart';
import '../warranty/warranty_claims_screen.dart';
import '../sales/sales_history_screen.dart';
import '../../widgets/clever_logo_animated.dart' show CleverLogoAnimated, CleverLogoTheme, CleverColors;

final selectedIndexProvider = StateProvider<int>((ref) => 0);

class NavigationShell extends ConsumerWidget {
  const NavigationShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedIndex = ref.watch(selectedIndexProvider);
    final authState = ref.watch(authNotifierProvider);
    final isOnline = ref.watch(isOnlineProvider);

    final items = _buildNavigationItems(authState.role);
    final screens = _buildScreens(authState.role);

    return NavigationView(
      appBar: NavigationAppBar(
        automaticallyImplyLeading: false,
        title: Row(
          children: [
            CleverLogoAnimated(
              size: 34,
              theme: FluentTheme.of(context).brightness == Brightness.dark
                  ? CleverLogoTheme.dark
                  : CleverLogoTheme.light,
            ),
            const SizedBox(width: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: CleverColors.purple,
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Text(
                'POS',
                style: TextStyle(
                  fontFamily: 'JetBrainsMono',
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  letterSpacing: 1,
                ),
              ),
            ),
          ],
        ),
        actions: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // New version available
            const _UpdateButton(),
            // Sync status indicator
            _SyncStatusIndicator(isOnline: isOnline),
            const SizedBox(width: 16),
            // User info
            if (authState.user != null)
              Row(
                children: [
                  Icon(
                    FluentIcons.contact,
                    size: 20,
                    color: FluentTheme.of(context).typography.body?.color,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    authState.user!.email ?? 'User',
                    style: FluentTheme.of(context).typography.body,
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.primary(context).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      authState.role?.displayName ?? 'Unknown',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.primary(context),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            const SizedBox(width: 16),
            // Sign out button
            IconButton(
              icon: const Icon(FluentIcons.sign_out),
              onPressed: () => _showSignOutDialog(context, ref),
            ),
            const SizedBox(width: 8),
          ],
        ),
      ),
      pane: NavigationPane(
        selected: selectedIndex,
        onChanged: (index) {
          ref.read(selectedIndexProvider.notifier).state = index;
        },
        displayMode: PaneDisplayMode.compact,
        items: items,
        footerItems: [
          PaneItem(
            icon: const Icon(FluentIcons.settings),
            title: const Text('Settings'),
            body: const SettingsScreen(),
          ),
        ],
      ),
    );
  }

  List<NavigationPaneItem> _buildNavigationItems(UserRole? role) {
    final items = <NavigationPaneItem>[
      PaneItem(
        icon: const Icon(FluentIcons.view_dashboard),
        title: const Text('Dashboard'),
        body: const DashboardScreen(),
      ),
      PaneItem(
        icon: const Icon(FluentIcons.shopping_cart),
        title: const Text('POS'),
        body: const PosScreen(),
      ),
      PaneItem(
        icon: const Icon(FluentIcons.history),
        title: const Text('Sales History'),
        body: const SalesHistoryScreen(),
      ),
    ];

    if (role?.canManageProducts ?? false) {
      items.addAll([
        PaneItemSeparator(),
        PaneItemHeader(header: const Text('Master Data')),
        PaneItem(
          icon: const Icon(FluentIcons.product),
          title: const Text('Products'),
          body: const ProductsScreen(),
        ),
        PaneItem(
          icon: const Icon(FluentIcons.people),
          title: const Text('Customers'),
          body: const CustomersScreen(),
        ),
        PaneItem(
          icon: const Icon(FluentIcons.factory),
          title: const Text('Suppliers'),
          body: const SuppliersScreen(),
        ),
      ]);
    }

    items.addAll([
      PaneItemSeparator(),
      PaneItemHeader(header: const Text('Purchasing')),
      PaneItem(
        icon: const Icon(FluentIcons.clipboard_list),
        title: const Text('Purchase Orders'),
        body: const PurchaseOrdersScreen(),
      ),
      PaneItem(
        icon: const Icon(FluentIcons.download),
        title: const Text('GRN'),
        body: const GrnScreen(),
      ),
      PaneItemSeparator(),
      PaneItemHeader(header: const Text('Operations')),
      PaneItem(
        icon: const Icon(FluentIcons.archive),
        title: const Text('Inventory'),
        body: const InventoryScreen(),
      ),
      PaneItem(
        icon: const Icon(FluentIcons.warning),
        title: const Text('Stock Losses'),
        body: const StockLossesScreen(),
      ),
      PaneItem(
        icon: const Icon(FluentIcons.certificate),
        title: const Text('Warranty Claims'),
        body: const WarrantyClaimsScreen(),
      ),
      PaneItem(
        icon: const Icon(FluentIcons.document),
        title: const Text('Quotations'),
        body: const QuotationsScreen(),
      ),
      PaneItem(
        icon: const Icon(FluentIcons.money),
        title: const Text('Credits'),
        body: const CreditsScreen(),
      ),
      PaneItem(
        icon: const Icon(FluentIcons.delivery_truck),
        title: const Text('Online Delivery'),
        body: const OnlineOrdersScreen(),
      ),
    ]);

    if (role?.canManageRepairs ?? false) {
      items.add(
        PaneItem(
          icon: const Icon(FluentIcons.repair),
          title: const Text('Repairs'),
          body: const RepairsScreen(),
        ),
      );
    }

    // Expenses - available to admin only
    if (role == UserRole.admin) {
      items.add(
        PaneItem(
          icon: const Icon(FluentIcons.calculator),
          title: const Text('Expenses'),
          body: const ExpensesScreen(),
        ),
      );
    }

    if (role?.canViewReports ?? false) {
      items.addAll([
        PaneItemSeparator(),
        PaneItem(
          icon: const Icon(FluentIcons.report_document),
          title: const Text('Reports'),
          body: const ReportsScreen(),
        ),
      ]);
    }

    return items;
  }

  List<Widget> _buildScreens(UserRole? role) {
    // This method is not actually used since screens are defined in NavigationPane
    return [];
  }

  void _showSignOutDialog(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder: (context) => ContentDialog(
        title: const Text('Sign Out'),
        content: const Text('Are you sure you want to sign out?'),
        actions: [
          Button(
            child: const Text('Cancel'),
            onPressed: () => Navigator.of(context).pop(),
          ),
          FilledButton(
            child: const Text('Sign Out'),
            onPressed: () {
              Navigator.of(context).pop();
              ref.read(authNotifierProvider.notifier).signOut();
            },
          ),
        ],
      ),
    );
  }
}

class _SyncStatusIndicator extends StatelessWidget {
  final bool isOnline;

  const _SyncStatusIndicator({required this.isOnline});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: isOnline ? 'Online - Syncing' : 'Offline - Local mode',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: isOnline
              ? AppTheme.successColor.withValues(alpha: 0.1)
              : AppTheme.warningColor.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isOnline ? FluentIcons.cloud : FluentIcons.plug_disconnected,
              size: 14,
              color: isOnline ? AppTheme.successColor : AppTheme.warningColor,
            ),
            const SizedBox(width: 4),
            Text(
              isOnline ? 'Online' : 'Offline',
              style: TextStyle(
                fontSize: 12,
                color: isOnline ? AppTheme.successColor : AppTheme.warningColor,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────────
// "Update available" button: checks GitHub Releases once at start
// and every 6 hours while the app is open.
// ──────────────────────────────────────────────────────────────
final appUpdateProvider = StreamProvider<AppUpdate?>((ref) async* {
  while (true) {
    yield await UpdateService.check();
    await Future<void>.delayed(const Duration(hours: 6));
  }
});

class _UpdateButton extends ConsumerWidget {
  const _UpdateButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final update = ref.watch(appUpdateProvider).valueOrNull;
    if (update == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(right: 16),
      child: FilledButton(
        onPressed: () => _showUpdateDialog(context, update),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(FluentIcons.download, size: 14),
            const SizedBox(width: 6),
            Text('Update ${update.version}'),
          ],
        ),
      ),
    );
  }

  static void _showUpdateDialog(BuildContext context, AppUpdate update) {
    showDialog(
      context: context,
      builder: (dialogContext) => ContentDialog(
        constraints: const BoxConstraints(maxWidth: 560),
        title: Text('Version ${update.version} is available'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('You have version ${AppConstants.appVersion}.'),
              if (update.notes.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(update.notes),
              ],
              const SizedBox(height: 12),
              const Text(
                'Download and run the installer. Your data is kept — it is '
                'stored on this computer and in the cloud. Close the POS '
                'before installing.',
                style: TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
        actions: [
          Button(
            child: const Text('Later'),
            onPressed: () => Navigator.pop(dialogContext),
          ),
          FilledButton(
            child: const Text('Download'),
            onPressed: () {
              launchUrl(Uri.parse(update.downloadUrl),
                  mode: LaunchMode.externalApplication);
              Navigator.pop(dialogContext);
            },
          ),
        ],
      ),
    );
  }
}
