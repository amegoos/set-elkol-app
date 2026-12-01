import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/route_names.dart';
import '../../../../core/domain/entities/promo_code.dart';
import '../../../../core/domain/entities/support_ticket.dart';
import '../../../../core/domain/entities/vendor.dart';
import '../../../../core/extensions/build_context_ext.dart';
import '../../../../core/localization/app_localizations.dart';
import '../../../../core/services/app_settings_service.dart';
import '../../../../core/services/promo_service.dart';
import '../../../../core/services/support_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../core/widgets/app_loading.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../customer/presentation/screens/ticket_conversation_screen.dart';
import '../providers/admin_providers.dart';

class AdminDashboardScreen extends ConsumerStatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  ConsumerState<AdminDashboardScreen> createState() =>
      _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends ConsumerState<AdminDashboardScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 7, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isAr = context.isAr;

    return Scaffold(
      backgroundColor: context.scaffoldBg,
      appBar: AppBar(
        title: Row(
          children: [
            const Icon(Icons.admin_panel_settings_rounded,
                color: AppColors.primary, size: 24),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                context.tr('لوحة إدارة ست الكل', 'Set El Kol Admin'),
                style: AppTypography.titleMedium
                    .copyWith(color: context.textPrimary),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: context.tr('المظهر', 'Theme'),
            icon: Icon(context.isDark
                ? Icons.light_mode_rounded
                : Icons.dark_mode_rounded),
            onPressed: () => ref.read(themeModeProvider.notifier).toggleTheme(),
          ),
          TextButton(
            onPressed: () => ref.read(localeProvider.notifier).toggleLocale(),
            child: Text(isAr ? 'EN' : 'عربي'),
          ),
          IconButton(
            tooltip: context.tr('تسجيل الخروج', 'Logout'),
            icon: const Icon(Icons.logout, color: AppColors.error),
            onPressed: () async {
              await ref.read(authProvider.notifier).signOut();
              if (context.mounted) context.go(RouteNames.login);
            },
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          labelColor: AppColors.primary,
          unselectedLabelColor: context.textSecondary,
          indicatorColor: AppColors.primary,
          tabs: [
            Tab(text: context.tr('نظرة عامة', 'Overview')),
            Tab(text: context.tr('المطابخ', 'Vendors')),
            Tab(text: context.tr('الأقسام والمنيو', 'Catalog')),
            Tab(text: context.tr('الطلبات والمدفوعات', 'Orders & Pay')),
            Tab(
              child: Builder(
                builder: (ctx) {
                  final tickets =
                      ref.watch(adminTicketsProvider).asData?.value ?? const [];
                  final unread = tickets.fold<int>(
                      0, (sum, t) => sum + (t.unreadByAdmin > 0 ? 1 : 0));
                  final label = ctx.tr('صندوق الدعم', 'Support Inbox');
                  if (unread == 0) return Text(label);
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(label),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: AppColors.primary,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '$unread',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            Tab(text: context.tr('العملاء والمستخدمون', 'Users')),
            Tab(text: context.tr('الإعدادات والبانرات', 'Settings')),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: const [
          _OverviewTab(),
          _VendorsTab(),
          _CatalogTab(),
          _OrdersAndPaymentsTab(),
          _AdminSupportInboxTab(),
          _UsersTab(),
          _SettingsAndBannersTab(),
        ],
      ),
    );
  }
}

// ── Tab 1: Overview ───────────────────────────────────────────────────────────

class _OverviewTab extends ConsumerWidget {
  const _OverviewTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final users = ref.watch(adminUsersProvider).asData?.value ?? const [];
    final vendors = ref.watch(adminVendorsProvider).asData?.value ?? const [];
    final products = ref.watch(adminProductsProvider).asData?.value ?? const [];
    final orders = ref.watch(adminOrdersProvider).asData?.value ?? const [];
    final tickets = ref.watch(adminTicketsProvider).asData?.value ?? const [];
    final settings = ref.watch(appSettingsProvider).asData?.value ?? const {};
    final commRate =
        (settings['commission_rate_percent'] as num?)?.toDouble() ?? 10.0;

    final customerCount =
        users.where((u) => (u['role'] ?? 'customer') == 'customer').length;
    final activeProducts =
        products.where((p) => p['is_deleted'] != true).length;
    final pendingVendors = vendors.where((v) => v.isVerified != true).length;
    final awaitingPayments =
        orders.where((o) => o.paymentStatus == 'awaiting_verification').length;
    final openTickets =
        tickets.where((t) => t.status == TicketStatus.open).length;
    final nonCancelledOrders = orders
        .where((o) => o.status != 'cancelled' && o.status != 'rejected')
        .toList();
    final grossGmv =
        nonCancelledOrders.fold<double>(0, (s, o) => s + o.totalAmount);
    final commissionTotal = grossGmv * (commRate / 100.0);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.55,
          children: [
            _KpiCard(
              title: context.tr('العملاء المسجلون', 'Customers'),
              value: '$customerCount',
              icon: Icons.people_alt_outlined,
              color: Colors.blue,
            ),
            _KpiCard(
              title: context.tr('المطابخ المسجلة', 'Kitchens'),
              value: '${vendors.length}',
              icon: Icons.storefront_rounded,
              color: AppColors.accent,
            ),
            _KpiCard(
              title: context.tr('الوجبات النشطة', 'Active Meals'),
              value: '$activeProducts',
              icon: Icons.restaurant_menu_rounded,
              color: AppColors.primary,
            ),
            _KpiCard(
              title: context.tr('إجمالي الطلبات', 'Total Orders'),
              value: '${orders.length}',
              icon: Icons.receipt_long_rounded,
              color: Colors.purple,
            ),
            _KpiCard(
              title: context.tr('حجم المبيعات (GMV)', 'Gross Volume'),
              value: '${grossGmv.toStringAsFixed(0)} ${context.tr('ج.م', 'EGP')}',
              icon: Icons.trending_up_rounded,
              color: Colors.teal,
            ),
            _KpiCard(
              title: context.tr(
                  'عمولة المنصة (${commRate.toStringAsFixed(0)}%)',
                  'Commission (${commRate.toStringAsFixed(0)}%)'),
              value:
                  '${commissionTotal.toStringAsFixed(0)} ${context.tr('ج.م', 'EGP')}',
              icon: Icons.account_balance_wallet_outlined,
              color: AppColors.success,
            ),
          ],
        ),
        const SizedBox(height: 18),
        Text(
          context.tr('تنبيهات تتطلب مراجعة الإدارة', 'Pending Admin Actions'),
          style: AppTypography.titleMedium.copyWith(color: context.textPrimary),
        ),
        const SizedBox(height: 10),
        _AlertTile(
          icon: Icons.verified_user_outlined,
          label: context.tr('مطابخ بانتظار التوثيق', 'Kitchens awaiting verification'),
          count: pendingVendors,
          color: AppColors.warning,
        ),
        _AlertTile(
          icon: Icons.payments_outlined,
          label: context.tr(
              'مدفوعات بانتظار تأكيد الإيصال', 'Payments awaiting verification'),
          count: awaitingPayments,
          color: AppColors.primary,
        ),
        _AlertTile(
          icon: Icons.support_agent_outlined,
          label: context.tr('تذاكر دعم فني مفتوحة', 'Open support tickets'),
          count: openTickets,
          color: Colors.blue,
        ),
      ],
    );
  }
}

// ── Tab 2: Vendors Management ─────────────────────────────────────────────────

class _VendorsTab extends ConsumerWidget {
  const _VendorsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vendorsAsync = ref.watch(adminVendorsProvider);
    final admin = ref.read(adminControlServiceProvider);

    return vendorsAsync.when(
      loading: () => const AppLoadingSpinner(),
      error: (e, _) => AppErrorWidget(
        message: context.tr('تعذر تحميل المطابخ', 'Failed to load vendors'),
      ),
      data: (vendors) {
        if (vendors.isEmpty) {
          return AppEmptyWidget(
            message: context.tr('لا توجد مطابخ مسجلة', 'No vendors found'),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: vendors.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (_, idx) {
            final v = vendors[idx];
            return Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: context.cardBg,
                borderRadius: AppRadius.card,
                border: Border.all(color: context.borderCol),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          v.name,
                          style: AppTypography.titleSmall
                              .copyWith(color: context.textPrimary),
                        ),
                      ),
                      _StatusChip(
                        label: v.isVerified == true
                            ? context.tr('موثق ✓', 'Verified')
                            : context.tr('قيد المراجعة', 'Unverified'),
                        color: v.isVerified == true
                            ? Colors.blue
                            : AppColors.warning,
                      ),
                      const SizedBox(width: 6),
                      _StatusChip(
                        label: v.isActive
                            ? context.tr('نشط', 'Active')
                            : context.tr('موقوف', 'Suspended'),
                        color: v.isActive ? AppColors.success : AppColors.error,
                      ),
                    ],
                  ),
                  if (v.governorate != null || v.area != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      '${v.governorate ?? ''} ${v.area ?? ''}',
                      style: AppTypography.bodySmall
                          .copyWith(color: context.textSecondary),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      if (v.isVerified != true)
                        ElevatedButton.icon(
                          onPressed: () => admin.manageVendor(v.id, 'approve'),
                          icon: const Icon(Icons.verified_outlined, size: 16),
                          label: Text(context.tr('اعتماد وتوثيق', 'Approve')),
                          style: ElevatedButton.styleFrom(
                            minimumSize: Size.zero,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 8),
                          ),
                        )
                      else
                        OutlinedButton(
                          onPressed: () => admin.manageVendor(v.id, 'unverify'),
                          child: Text(context.tr('إلغاء التوثيق', 'Unverify')),
                        ),
                      OutlinedButton.icon(
                        onPressed: () => admin.manageVendor(
                          v.id,
                          v.isActive ? 'suspend' : 'activate',
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor:
                              v.isActive ? AppColors.error : AppColors.success,
                        ),
                        icon: Icon(
                          v.isActive ? Icons.block_rounded : Icons.check_circle,
                          size: 16,
                        ),
                        label: Text(
                          v.isActive
                              ? context.tr('إيقاف المطبخ', 'Suspend')
                              : context.tr('تفعيل المطبخ', 'Activate'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

// ── Tab 3: Categories & Product Moderation ────────────────────────────────────

class _CatalogTab extends ConsumerWidget {
  const _CatalogTab();

  Future<void> _showAddCategoryDialog(
    BuildContext context,
    AdminControlService admin, {
    String? id,
    String initialAr = '',
    String initialEn = '',
    int initialOrder = 1,
  }) async {
    final arCtrl = TextEditingController(text: initialAr);
    final enCtrl = TextEditingController(text: initialEn);
    final orderCtrl = TextEditingController(text: '$initialOrder');

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: context.cardBg,
        title: Text(id == null
            ? context.tr('إضافة قسم جديد', 'Add Category')
            : context.tr('تعديل القسم', 'Edit Category')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: arCtrl,
              decoration:
                  InputDecoration(labelText: context.tr('الاسم بالعربية', 'Arabic Name')),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: enCtrl,
              decoration: InputDecoration(
                  labelText: context.tr('الاسم بالإنجليزية', 'English Name')),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: orderCtrl,
              keyboardType: TextInputType.number,
              decoration:
                  InputDecoration(labelText: context.tr('الترتيب', 'Sort Order')),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(context.tr('إلغاء', 'Cancel')),
          ),
          ElevatedButton(
            onPressed: () async {
              if (arCtrl.text.trim().isEmpty) return;
              await admin.saveCategory(
                id: id,
                name: arCtrl.text,
                nameEn: enCtrl.text,
                sortOrder: int.tryParse(orderCtrl.text) ?? 1,
              );
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: Text(context.tr('حفظ', 'Save')),
          ),
        ],
      ),
    );
    arCtrl.dispose();
    enCtrl.dispose();
    orderCtrl.dispose();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cats = ref.watch(adminCategoriesProvider).asData?.value ?? const [];
    final prods = ref.watch(adminProductsProvider).asData?.value ?? const [];
    final admin = ref.read(adminControlServiceProvider);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                context.tr('إدارة أقسام الطعام (${cats.length})',
                    'Food Categories (${cats.length})'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.titleMedium
                    .copyWith(color: context.textPrimary),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton.icon(
              onPressed: () =>
                  _showAddCategoryDialog(context, admin, initialOrder: cats.length + 1),
              icon: const Icon(Icons.add, size: 16),
              label: Text(context.tr('إضافة قسم', 'Add')),
              style: ElevatedButton.styleFrom(
                minimumSize: Size.zero,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (cats.isEmpty)
          Text(
            context.tr(
              'لا توجد أقسام مخصصة في RTDB (التطبيق يستخدم الأقسام الافتراضية حتى تتم إضافة أقسام هنا)',
              'No custom categories in RTDB yet.',
            ),
            style: AppTypography.bodySmall
                .copyWith(color: context.textSecondary),
          )
        else
          ...cats.map((c) => Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: context.cardBg,
                  borderRadius: AppRadius.medium,
                  border: Border.all(color: context.borderCol),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${c.sortOrder}. ${c.name} (${c.nameEn.isEmpty ? '-' : c.nameEn})',
                        style: AppTypography.bodyMedium
                            .copyWith(color: context.textPrimary),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      onPressed: () => _showAddCategoryDialog(
                        context,
                        admin,
                        id: c.id,
                        initialAr: c.name,
                        initialEn: c.nameEn,
                        initialOrder: c.sortOrder,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline,
                          size: 18, color: AppColors.error),
                      onPressed: () => admin.deleteCategory(c.id),
                    ),
                  ],
                ),
              )),

        const Divider(height: 28),
        Text(
          context.tr('مراقبة الوجبات والتمييز (${prods.length})',
              'Meal Moderation (${prods.length})'),
          style: AppTypography.titleMedium.copyWith(color: context.textPrimary),
        ),
        const SizedBox(height: 10),
        ...prods.map((p) {
          final id = p['id'].toString();
          final isFeatured = p['is_featured'] == true;
          final isDeleted = p['is_deleted'] == true;

          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: context.cardBg,
              borderRadius: AppRadius.medium,
              border: Border.all(color: context.borderCol),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        (p['name'] ?? '').toString(),
                        style: AppTypography.titleSmall.copyWith(
                          color: isDeleted ? context.textMuted : context.textPrimary,
                          decoration:
                              isDeleted ? TextDecoration.lineThrough : null,
                        ),
                      ),
                      Text(
                        '${p['price']} ${context.tr('ج.م', 'EGP')}${isDeleted ? ' • محذوف' : ''}',
                        style: AppTypography.bodySmall
                            .copyWith(color: context.textSecondary),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: context.tr('تمييز في الرئيسية', 'Feature on Home'),
                  icon: Icon(
                    isFeatured ? Icons.star_rounded : Icons.star_border_rounded,
                    color: isFeatured ? AppColors.starActive : context.textMuted,
                  ),
                  onPressed: () => admin.toggleProductFeatured(id, !isFeatured),
                ),
                IconButton(
                  tooltip: isDeleted
                      ? context.tr('استعادة', 'Restore')
                      : context.tr('إخفاء / حذف', 'Remove'),
                  icon: Icon(
                    isDeleted ? Icons.restore_rounded : Icons.delete_outline,
                    color: isDeleted ? AppColors.success : AppColors.error,
                  ),
                  onPressed: () => admin.toggleProductDeleted(id, !isDeleted),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }
}

// ── Tab 4: Orders, Payment Verification & Promos ──────────────────────────────

class _OrdersAndPaymentsTab extends ConsumerWidget {
  const _OrdersAndPaymentsTab();

  Future<void> _showCreatePromoDialog(
    BuildContext context,
    PromoService promoSvc,
    WidgetRef ref,
  ) async {
    final codeCtrl = TextEditingController();
    final valueCtrl = TextEditingController(text: '15');
    final minCtrl = TextEditingController(text: '100');
    PromoCodeType type = PromoCodeType.percentage;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          backgroundColor: context.cardBg,
          title: Text(context.tr('إنشاء كود خصم جديد', 'New Promo Code')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: codeCtrl,
                decoration: InputDecoration(
                    labelText: context.tr('الكود (مثال SAVE15)', 'Code')),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<PromoCodeType>(
                value: type,
                items: [
                  DropdownMenuItem(
                      value: PromoCodeType.percentage,
                      child: Text(context.tr('نسبة مئوية %', 'Percentage'))),
                  DropdownMenuItem(
                      value: PromoCodeType.fixedAmount,
                      child: Text(context.tr('مبلغ ثابت', 'Fixed Amount'))),
                  DropdownMenuItem(
                      value: PromoCodeType.freeDelivery,
                      child: Text(context.tr('توصيل مجاني', 'Free Delivery'))),
                ],
                onChanged: (v) {
                  if (v != null) setS(() => type = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: valueCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                    labelText: context.tr('قيمة الخصم', 'Discount Value')),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: minCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                    labelText: context.tr('الحد الأدنى للطلب', 'Min Order')),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(context.tr('إلغاء', 'Cancel')),
            ),
            ElevatedButton(
              onPressed: () async {
                final code = codeCtrl.text.trim().toUpperCase();
                if (code.isEmpty) return;
                await promoSvc.createPromoCode(
                  PromoCode(
                    id: '',
                    code: code,
                    type: type,
                    value: double.tryParse(valueCtrl.text) ?? 10,
                    minOrderAmount: double.tryParse(minCtrl.text) ?? 50,
                    isActive: true,
                    validFrom: DateTime.now().subtract(const Duration(days: 1)),
                    validUntil: DateTime.now().add(const Duration(days: 90)),
                  ),
                );
                ref.invalidate(adminPromosProvider);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: Text(context.tr('إنشاء', 'Create')),
            ),
          ],
        ),
      ),
    );
    codeCtrl.dispose();
    valueCtrl.dispose();
    minCtrl.dispose();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orders = ref.watch(adminOrdersProvider).asData?.value ?? const [];
    final promos = ref.watch(adminPromosProvider).asData?.value ?? const [];
    final admin = ref.read(adminControlServiceProvider);
    final promoSvc = ref.read(promoServiceProvider);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                context.tr('أكواد الخصم (${promos.length})',
                    'Promo Codes (${promos.length})'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.titleMedium
                    .copyWith(color: context.textPrimary),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton.icon(
              onPressed: () => _showCreatePromoDialog(context, promoSvc, ref),
              icon: const Icon(Icons.add, size: 16),
              label: Text(context.tr('كود خصم', 'New Promo')),
              style: ElevatedButton.styleFrom(
                minimumSize: Size.zero,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ...promos.map((pr) => Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: context.cardBg,
                borderRadius: AppRadius.medium,
                border: Border.all(color: context.borderCol),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${pr.code} (${pr.value.toStringAsFixed(0)}${pr.type == PromoCodeType.percentage ? '%' : ' ج.م'}) • ${pr.usageCount} استخدام',
                      style: AppTypography.bodyMedium
                          .copyWith(color: context.textPrimary),
                    ),
                  ),
                  Switch(
                    value: pr.isActive,
                    onChanged: (v) async {
                      await promoSvc.togglePromoStatus(pr.id, v);
                      ref.invalidate(adminPromosProvider);
                    },
                  ),
                ],
              ),
            )),

        const Divider(height: 28),
        Text(
          context.tr('جميع الطلبات والتحقق من الدفع (${orders.length})',
              'Orders & Payment Verification (${orders.length})'),
          style: AppTypography.titleMedium.copyWith(color: context.textPrimary),
        ),
        const SizedBox(height: 10),
        if (orders.isEmpty)
          AppEmptyWidget(
            message: context.tr('لا توجد طلبات مسجلة', 'No orders yet'),
          )
        else
          ...orders.map((o) {
            final needsVerify = o.paymentStatus == 'awaiting_verification';
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: context.cardBg,
                borderRadius: AppRadius.card,
                border: Border.all(
                  color: needsVerify ? AppColors.warning : context.borderCol,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          '#${o.orderNumber ?? o.id.substring(0, o.id.length > 8 ? 8 : o.id.length)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.titleSmall
                              .copyWith(color: context.textPrimary),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${o.totalAmount.toStringAsFixed(0)} ${context.tr('ج.م', 'EGP')}',
                        style: AppTypography.priceTag,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${o.customerName ?? 'عميل'} • ${o.status} • ${o.paymentMethod} (${o.paymentStatus})',
                    style: AppTypography.bodySmall
                        .copyWith(color: context.textSecondary),
                  ),
                  if (o.paymentReference != null &&
                      o.paymentReference!.isNotEmpty)
                    Text(
                      '${context.tr('مرجع التحويل:', 'Ref:')} ${o.paymentReference}',
                      style: AppTypography.labelSmall
                          .copyWith(color: AppColors.primary),
                    ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      if (o.paymentStatus != 'verified')
                        ElevatedButton.icon(
                          onPressed: () =>
                              admin.verifyOrderPayment(o.id, true),
                          icon: const Icon(Icons.verified, size: 15),
                          label: Text(
                              context.tr('تأكيد الدفع', 'Verify Payment')),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.success,
                            minimumSize: Size.zero,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                          ),
                        ),
                      if (o.status != 'cancelled' && o.status != 'completed')
                        OutlinedButton(
                          onPressed: () => admin.updateOrderStatus(
                            o.id,
                            'cancelled',
                            note: 'Cancelled by Admin',
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.error,
                            minimumSize: Size.zero,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                          ),
                          child: Text(context.tr('إلغاء الطلب', 'Cancel Order')),
                        ),
                    ],
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }
}

// ── Tab 5: Real-Time Admin Support Inbox ─────────────────────────────────────

class _AdminSupportInboxTab extends ConsumerStatefulWidget {
  const _AdminSupportInboxTab();

  @override
  ConsumerState<_AdminSupportInboxTab> createState() =>
      _AdminSupportInboxTabState();
}

class _AdminSupportInboxTabState extends ConsumerState<_AdminSupportInboxTab> {
  final _searchCtrl = TextEditingController();
  String _roleFilter = 'all'; // 'all' | 'customer' | 'vendor'
  String _statusFilter = 'all'; // 'all' | 'open' | 'in_progress' | 'resolved'
  SupportCategory? _categoryFilter;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Color _statusColor(TicketStatus s) {
    switch (s) {
      case TicketStatus.open:
        return AppColors.warning;
      case TicketStatus.inProgress:
        return Colors.blue;
      case TicketStatus.resolved:
      case TicketStatus.closed:
        return AppColors.success;
    }
  }

  String _formatDate(DateTime dt) {
    final d = dt.toLocal();
    return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year} • ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final isAr = context.isAr;
    final tickets = ref.watch(adminTicketsProvider).asData?.value ?? const [];
    final supportSvc = ref.read(supportServiceProvider);
    final query = _searchCtrl.text.trim().toLowerCase();

    final filtered = tickets.where((t) {
      if (_roleFilter != 'all' && t.userRole != _roleFilter) return false;
      if (_statusFilter != 'all' && t.status.dbValue != _statusFilter) {
        return false;
      }
      if (_categoryFilter != null && t.category != _categoryFilter) {
        return false;
      }
      if (query.isNotEmpty) {
        final haystack = [
          t.displayCode,
          t.subject,
          t.userName ?? '',
          t.userEmail ?? '',
          t.orderId ?? '',
          t.lastMessage ?? '',
        ].join(' ').toLowerCase();
        if (!haystack.contains(query)) return false;
      }
      return true;
    }).toList();

    final unreadCount = tickets.where((t) => t.unreadByAdmin > 0).length;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                context.tr(
                  'صندوق الدعم والشكاوى (${tickets.length})',
                  'Support Inbox (${tickets.length})',
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.titleMedium
                    .copyWith(color: context.textPrimary),
              ),
            ),
            if (unreadCount > 0) ...[
              const SizedBox(width: 8),
              _StatusChip(
                label: context.tr('$unreadCount غير مقروءة', '$unreadCount Unread'),
                color: AppColors.primary,
              ),
            ],
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _searchCtrl,
          onChanged: (_) => setState(() {}),
          style: TextStyle(color: context.textPrimary),
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search_rounded, size: 20),
            suffixIcon: query.isNotEmpty
                ? IconButton(
                    icon: const Icon(Icons.clear, size: 18),
                    onPressed: () {
                      _searchCtrl.clear();
                      setState(() {});
                    },
                  )
                : null,
            hintText: context.tr(
              'بحث برقم التذكرة، الاسم، البريد، الموضوع أو رقم الطلب...',
              'Search ticket #, name, email, subject or order ID...',
            ),
            isDense: true,
            filled: true,
            fillColor: context.inputBg,
            border: OutlineInputBorder(
              borderRadius: AppRadius.input,
              borderSide: BorderSide(color: context.borderCol),
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Filter: Account Role
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final opt in [
                ('all', context.tr('كل الحسابات', 'All Roles')),
                ('customer', context.tr('العملاء', 'Customers')),
                ('vendor', context.tr('الطاهيات / البائعين', 'Vendors')),
              ])
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: ChoiceChip(
                    label: Text(opt.$2),
                    selected: _roleFilter == opt.$1,
                    onSelected: (_) => setState(() => _roleFilter = opt.$1),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),

        // Filter: Status
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final opt in [
                ('all', context.tr('كل الحالات', 'All Status')),
                ('open', context.tr('مفتوحة', 'Open')),
                ('in_progress', context.tr('قيد المعالجة', 'In Progress')),
                ('resolved', context.tr('تم الحل', 'Resolved')),
              ])
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: ChoiceChip(
                    label: Text(opt.$2),
                    selected: _statusFilter == opt.$1,
                    onSelected: (_) => setState(() => _statusFilter = opt.$1),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // Filter: Category
        DropdownButtonFormField<SupportCategory?>(
          isExpanded: true,
          value: _categoryFilter,
          decoration: InputDecoration(
            labelText: context.tr('تصفية حسب التصنيف', 'Filter by Category'),
            isDense: true,
            filled: true,
            fillColor: context.inputBg,
            border: OutlineInputBorder(
              borderRadius: AppRadius.input,
              borderSide: BorderSide(color: context.borderCol),
            ),
          ),
          items: [
            DropdownMenuItem<SupportCategory?>(
              value: null,
              child: Text(context.tr('جميع التصنيفات', 'All Categories')),
            ),
            ...SupportCategory.values.map(
              (c) => DropdownMenuItem<SupportCategory?>(
                value: c,
                child: Text(c.label(isAr)),
              ),
            ),
          ],
          onChanged: (v) => setState(() => _categoryFilter = v),
        ),
        const SizedBox(height: 14),

        if (filtered.isEmpty)
          AppEmptyWidget(
            message: context.tr(
              'لا توجد تذاكر تطابق التصفية المحددة',
              'No matching support tickets found',
            ),
            icon: Icons.support_agent_outlined,
          )
        else
          ...filtered.map((t) {
            final sColor = _statusColor(t.status);
            final isVendor = t.userRole == 'vendor';
            return InkWell(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => TicketConversationScreen(
                    ticketId: t.id,
                    isAdminView: true,
                  ),
                ),
              ),
              borderRadius: AppRadius.card,
              child: Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: context.cardBg,
                  borderRadius: AppRadius.card,
                  border: Border.all(
                    color: t.unreadByAdmin > 0
                        ? AppColors.primary
                        : context.borderCol,
                    width: t.unreadByAdmin > 0 ? 1.5 : 1,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${t.displayCode} • ${t.subject}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.titleSmall.copyWith(
                              color: context.textPrimary,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _StatusChip(
                          label: t.status.label(isAr),
                          color: sColor,
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _StatusChip(
                          label: isVendor
                              ? context.tr('طاهية / بائعة', 'Vendor')
                              : context.tr('عميل', 'Customer'),
                          color: isVendor ? AppColors.accent : Colors.indigo,
                        ),
                        _StatusChip(
                          label: t.category.label(isAr),
                          color: Colors.blueGrey,
                        ),
                        if (t.orderId != null && t.orderId!.isNotEmpty)
                          _StatusChip(
                            label: '#${t.orderId}',
                            color: Colors.teal,
                          ),
                        if (t.unreadByAdmin > 0)
                          _StatusChip(
                            label: context.tr(
                              'رسالة جديدة (${t.unreadByAdmin})',
                              '${t.unreadByAdmin} Unread',
                            ),
                            color: AppColors.primary,
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${t.userName ?? 'مستخدم'}${t.userEmail != null && t.userEmail!.isNotEmpty ? ' • ${t.userEmail}' : ''}',
                      style: AppTypography.bodySmall.copyWith(
                        color: context.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (t.lastMessage != null && t.lastMessage!.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        t.lastMessage!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.bodySmall
                            .copyWith(color: context.textSecondary),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Text(
                      _formatDate(t.createdAt),
                      style: AppTypography.labelSmall
                          .copyWith(color: context.textMuted),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        ElevatedButton.icon(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => TicketConversationScreen(
                                ticketId: t.id,
                                isAdminView: true,
                              ),
                            ),
                          ),
                          icon: const Icon(Icons.reply_rounded, size: 15),
                          label: Text(
                              context.tr('فتح والرد', 'Open & Reply')),
                          style: ElevatedButton.styleFrom(
                            minimumSize: Size.zero,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 6),
                          ),
                        ),
                        if (t.status == TicketStatus.open)
                          OutlinedButton(
                            onPressed: () => supportSvc.updateTicketStatus(
                                t.id, TicketStatus.inProgress),
                            style: OutlinedButton.styleFrom(
                              minimumSize: Size.zero,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                            ),
                            child: Text(
                                context.tr('قيد المعالجة', 'In Progress')),
                          ),
                        if (t.status != TicketStatus.resolved)
                          OutlinedButton(
                            onPressed: () => supportSvc.updateTicketStatus(
                                t.id, TicketStatus.resolved),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.success,
                              minimumSize: Size.zero,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                            ),
                            child: Text(context.tr('تم الحل ✓', 'Resolve')),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }
}

// ── Tab 6: User Accounts ──────────────────────────────────────────────────────

class _UsersTab extends ConsumerWidget {
  const _UsersTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final users = ref.watch(adminUsersProvider).asData?.value ?? const [];
    final admin = ref.read(adminControlServiceProvider);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          context.tr('حسابات المستخدمين (${users.length})',
              'User Accounts (${users.length})'),
          style: AppTypography.titleMedium.copyWith(color: context.textPrimary),
        ),
        const SizedBox(height: 8),
        ...users.map((u) {
          final uid = u['id'].toString();
          final role = (u['role'] ?? 'customer').toString();
          final suspended = u['is_suspended'] == true;
          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: context.cardBg,
              borderRadius: AppRadius.medium,
              border: Border.all(color: context.borderCol),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        (u['full_name'] ?? 'مستخدم').toString(),
                        style: AppTypography.titleSmall
                            .copyWith(color: context.textPrimary),
                      ),
                      Text(
                        '${u['email'] ?? u['phone'] ?? ''} • $role',
                        style: AppTypography.bodySmall
                            .copyWith(color: context.textSecondary),
                      ),
                    ],
                  ),
                ),
                if (role != 'admin')
                  OutlinedButton(
                    onPressed: () =>
                        admin.manageUserSuspended(uid, !suspended),
                    style: OutlinedButton.styleFrom(
                      foregroundColor:
                          suspended ? AppColors.success : AppColors.error,
                      minimumSize: Size.zero,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                    ),
                    child: Text(
                      suspended
                          ? context.tr('تفعيل', 'Activate')
                          : context.tr('إيقاف', 'Suspend'),
                    ),
                  ),
              ],
            ),
          );
        }),
      ],
    );
  }
}

// ── Tab 6: Platform Settings & Banners ────────────────────────────────────────

class _SettingsAndBannersTab extends ConsumerWidget {
  const _SettingsAndBannersTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settingsAsync = ref.watch(appSettingsProvider);
    final banners = ref.watch(adminBannersProvider).asData?.value ?? const [];
    final admin = ref.read(adminControlServiceProvider);

    return settingsAsync.when(
      loading: () => const AppLoadingSpinner(),
      error: (e, _) => AppErrorWidget(
        message: context.tr('تعذر تحميل الإعدادات', 'Failed to load settings'),
      ),
      data: (settings) {
        final maintenance = settings['maintenance_mode'] == true;
        final instapay = settings['instapay_enabled'] != false;
        final vodafone = settings['vodafone_cash_enabled'] != false;
        final commRate =
            (settings['commission_rate_percent'] as num?)?.toDouble() ?? 10.0;
        final defaultFee =
            (settings['default_delivery_fee'] as num?)?.toDouble() ?? 25.0;

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              context.tr('إعدادات المنصة والعمولة', 'Platform Configuration'),
              style: AppTypography.titleMedium
                  .copyWith(color: context.textPrimary),
            ),
            const SizedBox(height: 10),
            Container(
              decoration: BoxDecoration(
                color: context.cardBg,
                borderRadius: AppRadius.card,
                border: Border.all(color: context.borderCol),
              ),
              child: Column(
                children: [
                  SwitchListTile(
                    title: Text(context.tr('وضع الصيانة', 'Maintenance Mode'),
                        style: TextStyle(color: context.textPrimary)),
                    value: maintenance,
                    onChanged: (v) =>
                        admin.updatePlatformSetting('maintenance_mode', v),
                  ),
                  SwitchListTile(
                    title: Text(context.tr('تفعيل إنستاباي', 'Enable InstaPay'),
                        style: TextStyle(color: context.textPrimary)),
                    value: instapay,
                    onChanged: (v) =>
                        admin.updatePlatformSetting('instapay_enabled', v),
                  ),
                  SwitchListTile(
                    title: Text(
                        context.tr('تفعيل فودافون كاش', 'Enable Vodafone Cash'),
                        style: TextStyle(color: context.textPrimary)),
                    value: vodafone,
                    onChanged: (v) => admin.updatePlatformSetting(
                        'vodafone_cash_enabled', v),
                  ),
                  ListTile(
                    title: Text(
                      context.tr('نسبة عمولة المنصة', 'Commission Rate (%)'),
                      style: TextStyle(color: context.textPrimary),
                    ),
                    trailing: Text('${commRate.toStringAsFixed(0)}%',
                        style: AppTypography.titleSmall),
                    onTap: () => _editNumberSetting(
                      context,
                      title: context.tr('تعديل نسبة العمولة %', 'Commission %'),
                      current: commRate,
                      onSave: (val) => admin.updatePlatformSetting(
                          'commission_rate_percent', val),
                    ),
                  ),
                  ListTile(
                    title: Text(
                      context.tr(
                          'رسوم التوصيل الافتراضية', 'Default Delivery Fee'),
                      style: TextStyle(color: context.textPrimary),
                    ),
                    trailing: Text(
                        '${defaultFee.toStringAsFixed(0)} ${context.tr('ج.م', 'EGP')}',
                        style: AppTypography.titleSmall),
                    onTap: () => _editNumberSetting(
                      context,
                      title:
                          context.tr('رسوم التوصيل الافتراضية', 'Delivery Fee'),
                      current: defaultFee,
                      onSave: (val) => admin.updatePlatformSetting(
                          'default_delivery_fee', val),
                    ),
                  ),
                ],
              ),
            ),

            const Divider(height: 28),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    context.tr('بانرات الرئيسية (${banners.length})',
                        'Home Banners (${banners.length})'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.titleMedium
                        .copyWith(color: context.textPrimary),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  onPressed: () => _addBannerDialog(context, admin),
                  icon: const Icon(Icons.add, size: 16),
                  label: Text(context.tr('إضافة بانر', 'Add Banner')),
                  style: ElevatedButton.styleFrom(
                    minimumSize: Size.zero,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ...banners.map((b) => Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: context.cardBg,
                    borderRadius: AppRadius.medium,
                    border: Border.all(color: context.borderCol),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              (b['title'] ?? '').toString(),
                              style: AppTypography.titleSmall
                                  .copyWith(color: context.textPrimary),
                            ),
                            Text(
                              (b['subtitle'] ?? '').toString(),
                              style: AppTypography.bodySmall
                                  .copyWith(color: context.textSecondary),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline,
                            color: AppColors.error),
                        onPressed: () => admin.deleteBanner(b['id'].toString()),
                      ),
                    ],
                  ),
                )),
          ],
        );
      },
    );
  }

  Future<void> _editNumberSetting(
    BuildContext context, {
    required String title,
    required double current,
    required Future<void> Function(double) onSave,
  }) async {
    final ctrl = TextEditingController(text: current.toStringAsFixed(0));
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: context.cardBg,
        title: Text(title),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(context.tr('إلغاء', 'Cancel')),
          ),
          ElevatedButton(
            onPressed: () async {
              final v = double.tryParse(ctrl.text.trim());
              if (v != null && v >= 0) {
                await onSave(v);
                if (ctx.mounted) Navigator.pop(ctx);
              }
            },
            child: Text(context.tr('حفظ', 'Save')),
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  Future<void> _addBannerDialog(
      BuildContext context, AdminControlService admin) async {
    final titleCtrl = TextEditingController();
    final subCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: context.cardBg,
        title: Text(context.tr('إضافة بانر ترويجي', 'Add Banner')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: titleCtrl,
              decoration:
                  InputDecoration(labelText: context.tr('العنوان الرئيسي', 'Title')),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: subCtrl,
              decoration:
                  InputDecoration(labelText: context.tr('النص الفرعي', 'Subtitle')),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(context.tr('إلغاء', 'Cancel')),
          ),
          ElevatedButton(
            onPressed: () async {
              if (titleCtrl.text.trim().isEmpty) return;
              await admin.saveBanner(
                  title: titleCtrl.text, subtitle: subCtrl.text);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: Text(context.tr('نشر', 'Publish')),
          ),
        ],
      ),
    );
    titleCtrl.dispose();
    subCtrl.dispose();
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String title;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: context.cardBg,
        borderRadius: AppRadius.card,
        border: Border.all(color: context.borderCol),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(height: 4),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                value,
                maxLines: 1,
                style: AppTypography.titleMedium
                    .copyWith(color: color, fontWeight: FontWeight.bold),
              ),
            ),
          ),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style:
                AppTypography.bodySmall.copyWith(color: context.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _AlertTile extends StatelessWidget {
  const _AlertTile({
    required this.icon,
    required this.label,
    required this.count,
    required this.color,
  });

  final IconData icon;
  final String label;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.cardBg,
        borderRadius: AppRadius.medium,
        border: Border.all(color: context.borderCol),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(label,
                style: AppTypography.bodyMedium
                    .copyWith(color: context.textPrimary)),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              borderRadius: AppRadius.chip,
            ),
            child: Text(
              '$count',
              style: AppTypography.labelSmall
                  .copyWith(color: color, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: AppRadius.chip,
      ),
      child: Text(
        label,
        style: AppTypography.labelSmall
            .copyWith(color: color, fontWeight: FontWeight.bold),
      ),
    );
  }
}
