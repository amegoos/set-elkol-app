import 'dart:typed_data';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/domain/entities/order_model.dart';
import '../../../../core/domain/entities/support_ticket.dart';
import '../../../../core/domain/entities/user_profile.dart';
import '../../../../core/extensions/build_context_ext.dart';
import '../../../../core/network/firebase_providers.dart';
import '../../../../core/services/support_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_loading.dart';
import '../../../../core/widgets/app_smart_image.dart';
import '../../../admin/presentation/providers/admin_providers.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../providers/customer_providers.dart';

class TicketConversationScreen extends ConsumerStatefulWidget {
  const TicketConversationScreen({
    super.key,
    required this.ticketId,
    this.isAdminView = false,
  });

  final String ticketId;
  final bool isAdminView;

  @override
  ConsumerState<TicketConversationScreen> createState() =>
      _TicketConversationScreenState();
}

class _TicketConversationScreenState
    extends ConsumerState<TicketConversationScreen> {
  final _replyCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  bool _sending = false;
  bool _updatingMeta = false;
  Uint8List? _pendingImageBytes;
  String? _pendingImageName;
  String? _pendingRequestId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(supportServiceProvider).markTicketRead(
              ticketId: widget.ticketId,
              asAdmin: widget.isAdminView,
            );
      }
    });
  }

  @override
  void dispose() {
    _replyCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAttachment() async {
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        imageQuality: 82,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (bytes.lengthInBytes > 5 * 1024 * 1024) {
        if (!mounted) return;
        context.showSnack(
          context.tr(
            'حجم الصورة يتجاوز 5 ميجابايت',
            'Image exceeds 5 MB limit',
          ),
          isError: true,
        );
        return;
      }
      if (!mounted) return;
      setState(() {
        _pendingImageBytes = bytes;
        _pendingImageName = picked.name;
      });
    } catch (e) {
      if (mounted) {
        context.showSnack(
          context.tr('تعذر اختيار الصورة: $e', 'Failed to pick image: $e'),
          isError: true,
        );
      }
    }
  }

  Future<void> _sendReply(SupportTicket? ticket) async {
    final text = _replyCtrl.text.trim();
    if ((text.isEmpty && _pendingImageBytes == null) || _sending) return;

    final profile = ref.read(currentProfileProvider);
    final fbUser = Firebase.apps.isNotEmpty
        ? ref.read(firebaseAuthProvider).currentUser
        : null;
    final senderId = profile?.id ?? fbUser?.uid ?? '';
    if (senderId.isEmpty) {
      context.showSnack(
        context.tr('يجب تسجيل الدخول لإرسال الرد', 'Sign in required to reply'),
        isError: true,
      );
      return;
    }

    setState(() => _sending = true);
    try {
      final svc = ref.read(supportServiceProvider);
      _pendingRequestId ??= svc.newClientRequestId();

      final isAdmin = widget.isAdminView || (profile?.isAdmin ?? false);
      final senderName = profile?.name ??
          fbUser?.displayName ??
          (isAdmin ? 'فريق دعم ست الكل' : 'مستخدم ست الكل');
      final senderRole = isAdmin
          ? 'admin'
          : (profile?.role == UserRole.vendor ? 'vendor' : 'customer');
      final effectiveMsg = text.isNotEmpty
          ? text
          : context.tr('صورة مرفقة', 'Attached screenshot');

      final res = await svc.sendMessageWithResult(
        ticketId: widget.ticketId,
        senderId: senderId,
        senderName: senderName,
        senderRole: senderRole,
        message: effectiveMsg,
        isFromAdmin: isAdmin,
        pendingAttachmentBytes: _pendingImageBytes,
        pendingAttachmentFileName: _pendingImageName,
        attachmentOwnerUid: ticket?.userId ?? senderId,
        clientRequestId: _pendingRequestId,
        queueIfOffline: true,
      );

      if (!mounted) return;
      if (res.ok) {
        _replyCtrl.clear();
        setState(() {
          _pendingImageBytes = null;
          _pendingImageName = null;
          _pendingRequestId = null;
        });
        if (_scrollCtrl.hasClients) {
          _scrollCtrl.animateTo(
            _scrollCtrl.position.maxScrollExtent + 160,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          );
        }
      } else if (res.queuedOffline) {
        _replyCtrl.clear();
        setState(() {
          _pendingImageBytes = null;
          _pendingImageName = null;
          _pendingRequestId = null;
        });
        ref.read(supportOutboxRefreshProvider.notifier).state++;
        context.showSnack(
          context.tr(
            'تم حفظ الرد محلياً لعدم توفر اتصال، ويمكنك إعادة المحاولة.',
            'Reply saved offline in retry queue.',
          ),
        );
      } else {
        context.showSnack(
          context.tr(
            'تعذر إرسال الرسالة، اضغط إرسال لإعادة المحاولة بأمان',
            'Failed to send reply; tap send to safely retry',
          ),
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _changeStatus(TicketStatus status) async {
    if (!widget.isAdminView || _updatingMeta) return;
    setState(() => _updatingMeta = true);
    try {
      final ok = await ref
          .read(supportServiceProvider)
          .updateTicketStatus(widget.ticketId, status);
      if (!mounted) return;
      context.showSnack(
        ok
            ? context.tr('تم تحديث حالة التذكرة ✓', 'Ticket status updated ✓')
            : context.tr('تعذر تحديث الحالة', 'Status update failed'),
        isError: !ok,
      );
    } finally {
      if (mounted) setState(() => _updatingMeta = false);
    }
  }

  Future<void> _changePriority(TicketPriority priority) async {
    if (!widget.isAdminView || _updatingMeta) return;
    setState(() => _updatingMeta = true);
    try {
      final ok = await ref
          .read(supportServiceProvider)
          .updateTicketPriority(widget.ticketId, priority);
      if (!mounted) return;
      context.showSnack(
        ok
            ? context.tr('تم تحديث الأولوية ✓', 'Priority updated ✓')
            : context.tr('تعذر تحديث الأولوية', 'Priority update failed'),
        isError: !ok,
      );
    } finally {
      if (mounted) setState(() => _updatingMeta = false);
    }
  }

  Future<void> _showAssignAdminSheet(SupportTicket ticket) async {
    final admins = await ref.read(authorizedAdminsProvider.future);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              ctx.tr('إسناد التذكرة إلى مشرف معتمد', 'Assign to Authorized Admin'),
              style: AppTypography.titleMedium
                  .copyWith(color: ctx.textPrimary, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            if (admins.isEmpty)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  ctx.tr(
                    'لا يوجد مشرفون مسجلون في قائمة /admins بعد',
                    'No authorized admins registered under /admins yet',
                  ),
                  style: AppTypography.bodySmall
                      .copyWith(color: ctx.textSecondary),
                ),
              )
            else
              ...admins.map(
                (a) => ListTile(
                  leading: const Icon(Icons.admin_panel_settings_rounded,
                      color: AppColors.primary),
                  title: Text(a.name,
                      style: TextStyle(color: ctx.textPrimary)),
                  subtitle: Text(a.email,
                      style: TextStyle(color: ctx.textSecondary)),
                  trailing: ticket.assignedAdminId == a.uid
                      ? const Icon(Icons.check_circle, color: AppColors.success)
                      : null,
                  onTap: () async {
                    Navigator.pop(ctx);
                    final ok = await ref
                        .read(supportServiceProvider)
                        .assignTicket(
                          ticketId: ticket.id,
                          assigneeUid: a.uid,
                        );
                    if (mounted) {
                      context.showSnack(
                        ok
                            ? context.tr(
                                'تم إسناد التذكرة إلى ${a.name} ✓',
                                'Assigned to ${a.name} ✓',
                              )
                            : context.tr(
                                'فشل الإسناد (يتطلب حساب مشرف معتمد)',
                                'Assignment denied (admin required)',
                              ),
                        isError: !ok,
                      );
                    }
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _showAuditHistorySheet(BuildContext context, SupportTicket ticket) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.cardBg,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => Consumer(
        builder: (c, sheetRef, _) {
          final logsAsync = sheetRef.watch(adminAuditLogsProvider);
          return DraggableScrollableSheet(
            initialChildSize: 0.55,
            minChildSize: 0.35,
            maxChildSize: 0.85,
            expand: false,
            builder: (_, scrollCtrl) => Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ctx.tr(
                      'سجل التدقيق غير القابل للتعديل (${ticket.displayCode})',
                      'Immutable Audit Trail (${ticket.displayCode})',
                    ),
                    style: AppTypography.titleSmall.copyWith(
                      color: ctx.textPrimary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: logsAsync.when(
                      loading: () => const AppLoadingSpinner(),
                      error: (_, __) => AppErrorWidget(
                        message: ctx.tr('تعذر تحميل السجل', 'Failed to load log'),
                      ),
                      data: (logs) {
                        final matched = logs
                            .where((l) => l.targetId == ticket.id)
                            .toList();
                        if (matched.isEmpty) {
                          return AppEmptyWidget(
                            message: ctx.tr(
                              'لا توجد حركات تدقيق مسجلة لهذه التذكرة بعد',
                              'No audit logs recorded for this ticket yet',
                            ),
                            icon: Icons.history_rounded,
                          );
                        }
                        return ListView.separated(
                          controller: scrollCtrl,
                          itemCount: matched.length,
                          separatorBuilder: (_, __) => const Divider(height: 12),
                          itemBuilder: (_, idx) {
                            final l = matched[idx];
                            return ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.verified_user_outlined,
                                  color: AppColors.primary, size: 20),
                              title: Text(l.summary,
                                  style: AppTypography.bodySmall
                                      .copyWith(color: ctx.textPrimary)),
                              subtitle: Text(
                                '${l.actorName ?? l.actorEmail ?? l.actorUid} • ${_formatDate(l.timestamp)}',
                                style: AppTypography.labelSmall
                                    .copyWith(color: ctx.textSecondary),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _openImageViewer(BuildContext context, String imageUrl) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(12),
        child: Stack(
          children: [
            InteractiveViewer(
              child: Center(
                child: AppSmartImage(
                  imageUrl: imageUrl,
                  fit: BoxFit.contain,
                ),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white),
                onPressed: () => Navigator.pop(ctx),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatDate(DateTime dt) {
    final d = dt.toLocal();
    final mm = d.month.toString().padLeft(2, '0');
    final dd = d.day.toString().padLeft(2, '0');
    final hh = d.hour.toString().padLeft(2, '0');
    final min = d.minute.toString().padLeft(2, '0');
    return '$dd/$mm • $hh:$min';
  }

  Color _statusColor(TicketStatus status) {
    switch (status) {
      case TicketStatus.open:
        return AppColors.warning;
      case TicketStatus.inProgress:
        return Colors.blue;
      case TicketStatus.resolved:
      case TicketStatus.closed:
        return AppColors.success;
    }
  }

  Color _priorityColor(TicketPriority priority) {
    switch (priority) {
      case TicketPriority.low:
        return Colors.blueGrey;
      case TicketPriority.normal:
        return Colors.teal;
      case TicketPriority.high:
        return AppColors.warning;
      case TicketPriority.critical:
        return AppColors.error;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = context.isAr;
    final ticketAsync = ref.watch(ticketDetailStreamProvider(widget.ticketId));
    final msgsAsync = ref.watch(ticketMessagesStreamProvider(widget.ticketId));
    final isOnline = ref.watch(firebaseOnlineProvider).asData?.value ?? true;
    final ticket = ticketAsync.asData?.value;

    OrderModel? linkedOrder;
    String? fallbackVendorName;
    if (ticket?.orderId != null && ticket!.orderId!.trim().isNotEmpty) {
      linkedOrder = ref
          .watch(orderDetailProvider(ticket.orderId!.trim()))
          .asData
          ?.value;
    }
    if (widget.isAdminView && ticket != null) {
      if (linkedOrder == null &&
          ticket.orderId != null &&
          ticket.orderId!.trim().isNotEmpty) {
        final adminOrders =
            ref.watch(adminOrdersProvider).asData?.value ?? const [];
        for (final o in adminOrders) {
          if (o.id == ticket.orderId!.trim()) {
            linkedOrder = o;
            break;
          }
        }
      }
      if ((ticket.vendorName == null || ticket.vendorName!.trim().isEmpty) &&
          ticket.vendorId != null &&
          ticket.vendorId!.trim().isNotEmpty) {
        final vendors =
            ref.watch(adminVendorsProvider).asData?.value ?? const [];
        for (final v in vendors) {
          if (v.id == ticket.vendorId!.trim()) {
            fallbackVendorName = v.name;
            break;
          }
        }
      }
    }
    final orderCtx = ticket?.resolveOrderContext(
      linkedOrder: linkedOrder,
      fallbackVendorName: fallbackVendorName,
    );

    return Scaffold(
      backgroundColor: context.scaffoldBg,
      appBar: AppBar(
        title: Text(
          ticket != null
              ? (widget.isAdminView
                  ? '${ticket.displayCode} — ${ticket.subject}'
                  : ticket.subject)
              : context.tr('رسالة الدعم', 'Support Message'),
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (widget.isAdminView && ticket != null) ...[
            IconButton(
              tooltip: context.tr('إسناد التذكرة', 'Assign Ticket'),
              icon: const Icon(Icons.person_add_alt_1_outlined),
              onPressed: () => _showAssignAdminSheet(ticket),
            ),
            IconButton(
              tooltip: context.tr('سجل التدقيق', 'Audit Trail'),
              icon: const Icon(Icons.history_rounded),
              onPressed: () => _showAuditHistorySheet(context, ticket),
            ),
          ],
        ],
      ),
      body: Column(
        children: [
          if (!isOnline)
            Container(
              width: double.infinity,
              color: AppColors.warning.withValues(alpha: 0.16),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Text(
                context.tr(
                  'غير متصل — سيتم حفظ الرسائل لإعادة الإرسال بأمان.',
                  'Offline — replies will be queued safely for retry.',
                ),
                style: AppTypography.labelSmall
                    .copyWith(color: AppColors.warning, fontWeight: FontWeight.bold),
              ),
            ),
          if (ticket != null)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(14, 12, 14, 4),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.cardBg,
                borderRadius: AppRadius.card,
                border: Border.all(
                  color: ticket.isOverdue
                      ? AppColors.error.withValues(alpha: 0.55)
                      : context.borderCol,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          ticket.subject,
                          style: AppTypography.titleSmall.copyWith(
                            color: context.textPrimary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (widget.isAdminView) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: _priorityColor(ticket.priority)
                                .withValues(alpha: 0.14),
                            borderRadius: AppRadius.chip,
                          ),
                          child: Text(
                            ticket.priority.label(isAr),
                            style: AppTypography.labelSmall.copyWith(
                              color: _priorityColor(ticket.priority),
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: _statusColor(ticket.status)
                              .withValues(alpha: 0.14),
                          borderRadius: AppRadius.chip,
                        ),
                        child: Text(
                          ticket.status.label(isAr),
                          style: AppTypography.labelSmall.copyWith(
                            color: _statusColor(ticket.status),
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (orderCtx != null && orderCtx.hasAny) ...[
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.06),
                        borderRadius: AppRadius.medium,
                        border: Border.all(
                          color: AppColors.primary.withValues(alpha: 0.2),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (orderCtx.productName != null &&
                              orderCtx.productName!.isNotEmpty)
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(
                                  Icons.restaurant_menu_rounded,
                                  size: 15,
                                  color: AppColors.primary,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    '${context.tr('المنتج / الوجبة:', 'Product / Meal:')} ${orderCtx.productName!}',
                                    style: AppTypography.labelMedium.copyWith(
                                      color: AppColors.primary,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          if (orderCtx.orderNumber != null &&
                              orderCtx.orderNumber!.isNotEmpty) ...[
                            if (orderCtx.productName != null &&
                                orderCtx.productName!.isNotEmpty)
                              const SizedBox(height: 3),
                            Row(
                              children: [
                                Icon(
                                  Icons.receipt_long_outlined,
                                  size: 14,
                                  color: context.textSecondary,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    '${context.tr('رقم الطلب:', 'Order:')} #${orderCtx.orderNumber!}',
                                    style: AppTypography.bodySmall
                                        .copyWith(color: context.textPrimary),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          if (orderCtx.vendorName != null &&
                              orderCtx.vendorName!.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                Icon(
                                  Icons.storefront_rounded,
                                  size: 14,
                                  color: context.textSecondary,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    '${context.tr('المطبخ:', 'Vendor:')} ${orderCtx.vendorName!}',
                                    style: AppTypography.bodySmall
                                        .copyWith(color: context.textPrimary),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  if (!widget.isAdminView)
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        _MetaBadge(
                          icon: Icons.mail_outline_rounded,
                          label: context.tr(
                            'الدعم الفني • setelkol.support@gmail.com',
                            'Support • setelkol.support@gmail.com',
                          ),
                        ),
                        _MetaBadge(
                          icon: Icons.schedule_rounded,
                          label: _formatDate(ticket.createdAt),
                        ),
                      ],
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        _MetaBadge(
                          icon: Icons.confirmation_number_outlined,
                          label: ticket.displayCode,
                        ),
                        _MetaBadge(
                          icon: ticket.userRole == 'vendor'
                              ? Icons.storefront_rounded
                              : Icons.person_outline_rounded,
                          label:
                              '${ticket.userName ?? (isAr ? 'مستخدم' : 'User')} (${ticket.userRole == 'vendor' ? context.tr('طاهية', 'Vendor') : context.tr('عميل', 'Customer')})',
                        ),
                        if (ticket.userEmail != null &&
                            ticket.userEmail!.isNotEmpty)
                          _MetaBadge(
                            icon: Icons.alternate_email_rounded,
                            label: ticket.userEmail!,
                          ),
                        _MetaBadge(
                          icon: Icons.category_outlined,
                          label: ticket.category.label(isAr),
                        ),
                        if (ticket.orderId != null && ticket.orderId!.isNotEmpty)
                          _MetaBadge(
                            icon: Icons.receipt_long_outlined,
                            label:
                                '#${orderCtx?.orderNumber ?? ticket.orderId!}',
                          ),
                        if (ticket.assignedAdminName != null ||
                            ticket.assignedAdminId != null)
                          _MetaBadge(
                            icon: Icons.support_agent_rounded,
                            label: context.tr(
                              'المسؤول: ${ticket.assignedAdminName ?? ticket.assignedAdminEmail ?? ticket.assignedAdminId}',
                              'Assigned: ${ticket.assignedAdminName ?? ticket.assignedAdminEmail ?? ticket.assignedAdminId}',
                            ),
                          ),
                        _MetaBadge(
                          icon: Icons.timer_outlined,
                          label: context.tr(
                            'أول رد: ${SupportTicket.formatDuration(ticket.firstResponseDuration, isAr: isAr)}',
                            '1st Resp: ${SupportTicket.formatDuration(ticket.firstResponseDuration, isAr: isAr)}',
                          ),
                        ),
                        if (ticket.resolutionDuration != null)
                          _MetaBadge(
                            icon: Icons.task_alt_rounded,
                            label: context.tr(
                              'زمن الحل: ${SupportTicket.formatDuration(ticket.resolutionDuration, isAr: isAr)}',
                              'Resolved: ${SupportTicket.formatDuration(ticket.resolutionDuration, isAr: isAr)}',
                            ),
                          ),
                        if (ticket.isOverdue)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppColors.error.withValues(alpha: 0.14),
                              borderRadius: AppRadius.chip,
                            ),
                            child: Text(
                              context.tr('متأخرة SLA', 'Overdue SLA'),
                              style: AppTypography.labelSmall.copyWith(
                                color: AppColors.error,
                                fontWeight: FontWeight.bold,
                                fontSize: 11,
                              ),
                            ),
                          ),
                        _MetaBadge(
                          icon: Icons.schedule_rounded,
                          label: _formatDate(ticket.createdAt),
                        ),
                      ],
                    ),
                  if (widget.isAdminView) ...[
                    const Divider(height: 16),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          context.tr('تحديث الحالة:', 'Status:'),
                          style: AppTypography.labelSmall.copyWith(
                            color: context.textSecondary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        for (final st in const [
                          TicketStatus.open,
                          TicketStatus.inProgress,
                          TicketStatus.resolved,
                          TicketStatus.closed,
                        ])
                          ChoiceChip(
                            label: Text(st.label(isAr)),
                            selected: ticket.status == st,
                            onSelected: _updatingMeta
                                ? null
                                : (_) => _changeStatus(st),
                            selectedColor:
                                _statusColor(st).withValues(alpha: 0.2),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          context.tr('الأولوية:', 'Priority:'),
                          style: AppTypography.labelSmall.copyWith(
                            color: context.textSecondary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        for (final pr in TicketPriority.values)
                          ChoiceChip(
                            label: Text(pr.label(isAr)),
                            selected: ticket.priority == pr,
                            onSelected: _updatingMeta
                                ? null
                                : (_) => _changePriority(pr),
                            selectedColor:
                                _priorityColor(pr).withValues(alpha: 0.2),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),

          // Live Message History
          Expanded(
            child: msgsAsync.when(
              loading: () => const AppLoadingSpinner(),
              error: (e, _) => AppErrorWidget(
                message: context.tr(
                  'تعذر تحميل الرسائل',
                  'Failed to load messages',
                ),
              ),
              data: (messages) {
                if (messages.isEmpty) {
                  return AppEmptyWidget(
                    message: context.tr(
                      'لا توجد رسائل بعد في هذه التذكرة',
                      'No messages in this ticket yet',
                    ),
                    icon: Icons.forum_outlined,
                  );
                }
                return ListView.builder(
                  controller: _scrollCtrl,
                  padding: const EdgeInsets.all(14),
                  itemCount: messages.length,
                  itemBuilder: (context, idx) {
                    final msg = messages[idx];
                    final isMine = widget.isAdminView
                        ? msg.isFromAdmin
                        : !msg.isFromAdmin;

                    return Align(
                      alignment: isMine
                          ? AlignmentDirectional.centerEnd
                          : AlignmentDirectional.centerStart,
                      child: Container(
                        constraints: BoxConstraints(
                          maxWidth: MediaQuery.of(context).size.width * 0.78,
                        ),
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: msg.isFromAdmin
                              ? (context.isDark
                                  ? AppColors.primary.withValues(alpha: 0.22)
                                  : AppColors.primary.withValues(alpha: 0.1))
                              : context.cardBg,
                          borderRadius: AppRadius.card,
                          border: Border.all(
                            color: msg.isFromAdmin
                                ? AppColors.primary.withValues(alpha: 0.45)
                                : context.borderCol,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  msg.isFromAdmin
                                      ? Icons.support_agent_rounded
                                      : (msg.senderRole == 'vendor'
                                          ? Icons.storefront_rounded
                                          : Icons.person_outline_rounded),
                                  size: 14,
                                  color: msg.isFromAdmin
                                      ? AppColors.primary
                                      : context.textSecondary,
                                ),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    msg.senderName ??
                                        (msg.isFromAdmin
                                            ? context.tr(
                                                'إدارة ست الكل', 'Set El Kol Admin')
                                            : context.tr('المستخدم', 'User')),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.labelSmall.copyWith(
                                      color: msg.isFromAdmin
                                          ? AppColors.primary
                                          : context.textSecondary,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Builder(
                              builder: (context) {
                                final explicitProduct =
                                    !SupportTicket.isGenericMealLabel(
                                            msg.productName)
                                        ? msg.productName!.trim()
                                        : null;
                                final resolvedProduct = explicitProduct ??
                                    (!msg.isFromAdmin && idx == 0
                                        ? orderCtx?.productName
                                        : null);
                                final resolvedOrderNo =
                                    msg.orderNumber ??
                                    (!msg.isFromAdmin && idx == 0
                                        ? orderCtx?.orderNumber
                                        : null);
                                if ((resolvedProduct == null ||
                                        resolvedProduct.isEmpty) &&
                                    (resolvedOrderNo == null ||
                                        resolvedOrderNo.isEmpty)) {
                                  return const SizedBox.shrink();
                                }
                                final parts = [
                                  if (resolvedProduct != null &&
                                      resolvedProduct.isNotEmpty)
                                    '${context.tr('المنتج:', 'Product:')} $resolvedProduct',
                                  if (resolvedOrderNo != null &&
                                      resolvedOrderNo.isNotEmpty)
                                    '#$resolvedOrderNo',
                                ].join(' • ');
                                return Container(
                                  margin: const EdgeInsets.only(bottom: 5),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: AppColors.primary
                                        .withValues(alpha: 0.08),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    parts,
                                    style: AppTypography.labelSmall.copyWith(
                                      color: AppColors.primary,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                );
                              },
                            ),
                            Text(
                              msg.message,
                              style: AppTypography.bodyMedium.copyWith(
                                color: context.textPrimary,
                                height: 1.45,
                              ),
                            ),
                            if (msg.attachmentUrl != null &&
                                msg.attachmentUrl!.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              GestureDetector(
                                onTap: () =>
                                    _openImageViewer(context, msg.attachmentUrl!),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: AppSmartImage(
                                    imageUrl: msg.attachmentUrl!,
                                    height: 150,
                                    width: double.infinity,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(height: 5),
                            Text(
                              _formatDate(msg.createdAt),
                              style: AppTypography.labelSmall.copyWith(
                                color: context.textMuted,
                                fontSize: 10.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),

          if (_pendingImageBytes != null)
            Container(
              color: context.cardBg,
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.memory(
                      _pendingImageBytes!,
                      width: 48,
                      height: 48,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _pendingImageName ?? 'screenshot.jpg',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodySmall
                          .copyWith(color: context.textPrimary),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => setState(() {
                      _pendingImageBytes = null;
                      _pendingImageName = null;
                    }),
                  ),
                ],
              ),
            ),

          // Reply Box
          Container(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
            decoration: BoxDecoration(
              color: context.cardBg,
              border: Border(top: BorderSide(color: context.borderCol)),
            ),
            child: SafeArea(
              top: false,
              child: Row(
                children: [
                  IconButton(
                    tooltip: context.tr('إرفاق صورة', 'Attach image'),
                    icon: const Icon(Icons.add_photo_alternate_outlined,
                        color: AppColors.primary),
                    onPressed: _sending ? null : _pickAttachment,
                  ),
                  Expanded(
                    child: TextField(
                      controller: _replyCtrl,
                      minLines: 1,
                      maxLines: 4,
                      style: TextStyle(color: context.textPrimary),
                      decoration: InputDecoration(
                        hintText: widget.isAdminView
                            ? context.tr(
                                'اكتب رد الإدارة للعميل أو الطاهية...',
                                'Write admin reply...',
                              )
                            : context.tr(
                                'اكتب رسالة متابعة لفريق الدعم...',
                                'Write a follow-up message...',
                              ),
                        hintStyle: TextStyle(
                            color: context.textMuted, fontSize: 13),
                        filled: true,
                        fillColor: context.inputBg,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(20),
                          borderSide: BorderSide(color: context.borderCol),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  CircleAvatar(
                    backgroundColor: AppColors.primary,
                    child: IconButton(
                      onPressed: _sending ? null : () => _sendReply(ticket),
                      icon: _sending
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.send_rounded,
                              color: Colors.white, size: 18),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MetaBadge extends StatelessWidget {
  const _MetaBadge({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: context.surfaceSubtle,
        borderRadius: AppRadius.chip,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: context.textSecondary),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.labelSmall
                  .copyWith(color: context.textSecondary, fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }
}
