import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/domain/entities/support_ticket.dart';
import '../../../../core/domain/entities/user_profile.dart';
import '../../../../core/extensions/build_context_ext.dart';
import '../../../../core/network/firebase_providers.dart';
import '../../../../core/services/support_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_loading.dart';
import '../../../auth/presentation/providers/auth_provider.dart';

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
  bool _updatingStatus = false;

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

  Future<void> _sendReply(SupportTicket? ticket) async {
    final text = _replyCtrl.text.trim();
    if (text.isEmpty || _sending) return;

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
      final isAdmin = widget.isAdminView || (profile?.isAdmin ?? false);
      final senderName = profile?.name ??
          fbUser?.displayName ??
          (isAdmin ? 'فريق دعم ست الكل' : 'مستخدم ست الكل');
      final senderRole = isAdmin
          ? 'admin'
          : (profile?.role == UserRole.vendor ? 'vendor' : 'customer');

      final ok = await ref.read(supportServiceProvider).sendMessage(
            ticketId: widget.ticketId,
            senderId: senderId,
            senderName: senderName,
            senderRole: senderRole,
            message: text,
            isFromAdmin: isAdmin,
          );

      if (!mounted) return;
      if (ok) {
        _replyCtrl.clear();
        if (_scrollCtrl.hasClients) {
          _scrollCtrl.animateTo(
            _scrollCtrl.position.maxScrollExtent + 120,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          );
        }
      } else {
        context.showSnack(
          context.tr('تعذر إرسال الرسالة، حاول مرة أخرى', 'Failed to send reply'),
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _changeStatus(TicketStatus status) async {
    if (!widget.isAdminView || _updatingStatus) return;
    setState(() => _updatingStatus = true);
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
      if (mounted) setState(() => _updatingStatus = false);
    }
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

  @override
  Widget build(BuildContext context) {
    final isAr = context.isAr;
    final ticketAsync = ref.watch(ticketDetailStreamProvider(widget.ticketId));
    final msgsAsync = ref.watch(ticketMessagesStreamProvider(widget.ticketId));
    final ticket = ticketAsync.asData?.value;

    return Scaffold(
      backgroundColor: context.scaffoldBg,
      appBar: AppBar(
        title: Text(
          ticket != null
              ? '${ticket.displayCode} — ${ticket.subject}'
              : context.tr('محادثة التذكرة', 'Ticket Conversation'),
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: Column(
        children: [
          if (ticket != null)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(14, 12, 14, 4),
              padding: const EdgeInsets.all(12),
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
                          ticket.subject,
                          style: AppTypography.titleSmall.copyWith(
                            color: context.textPrimary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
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
                          label: '#${ticket.orderId}',
                        ),
                      _MetaBadge(
                        icon: Icons.schedule_rounded,
                        label: _formatDate(ticket.createdAt),
                      ),
                    ],
                  ),
                  if (widget.isAdminView) ...[
                    const Divider(height: 18),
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
                        ])
                          ChoiceChip(
                            label: Text(st.label(isAr)),
                            selected: ticket.status == st,
                            onSelected: _updatingStatus
                                ? null
                                : (_) => _changeStatus(st),
                            selectedColor:
                                _statusColor(st).withValues(alpha: 0.2),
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
                            Text(
                              msg.message,
                              style: AppTypography.bodyMedium.copyWith(
                                color: context.textPrimary,
                                height: 1.45,
                              ),
                            ),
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

          // Reply Box
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            decoration: BoxDecoration(
              color: context.cardBg,
              border: Border(top: BorderSide(color: context.borderCol)),
            ),
            child: SafeArea(
              top: false,
              child: Row(
                children: [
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
