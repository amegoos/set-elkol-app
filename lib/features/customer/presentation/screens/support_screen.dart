import 'dart:typed_data';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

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
import '../../../vendor/presentation/providers/vendor_providers.dart';
import '../providers/customer_providers.dart';
import 'ticket_conversation_screen.dart';

class SupportScreen extends ConsumerStatefulWidget {
  const SupportScreen({
    super.key,
    this.initialOrderId,
    this.initialCategory,
  });

  final String? initialOrderId;
  final SupportCategory? initialCategory;

  @override
  ConsumerState<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends ConsumerState<SupportScreen> {
  final _subjectController = TextEditingController();
  final _messageController = TextEditingController();
  final _ticketSearchController = TextEditingController();

  late SupportCategory _category;
  TicketPriority _priority = TicketPriority.normal;
  String? _selectedOrderId;
  String? _pendingClientRequestId;
  Uint8List? _attachmentBytes;
  String? _attachmentFileName;
  bool _isSending = false;
  String _ticketQuery = '';

  @override
  void initState() {
    super.initState();
    _category = widget.initialCategory ?? SupportCategory.orderIssue;
    if (widget.initialOrderId != null &&
        widget.initialOrderId!.trim().isNotEmpty) {
      _selectedOrderId = widget.initialOrderId!.trim();
    }
  }

  @override
  void dispose() {
    _subjectController.dispose();
    _messageController.dispose();
    _ticketSearchController.dispose();
    super.dispose();
  }

  Future<void> _launchUrlSafe(String urlString) async {
    try {
      final uri = Uri.parse(urlString);
      final can = await canLaunchUrl(uri);
      if (can) {
        final launched =
            await launchUrl(uri, mode: LaunchMode.externalApplication);
        if (!launched && mounted) _fallbackCopy(urlString);
      } else {
        final launched = await launchUrl(uri);
        if (!launched && mounted) _fallbackCopy(urlString);
      }
    } catch (_) {
      if (mounted) _fallbackCopy(urlString);
    }
  }

  void _fallbackCopy(String urlString) {
    if (!mounted) return;
    if (urlString.startsWith('tel:')) {
      Clipboard.setData(const ClipboardData(text: '01067322605'));
      context.showSnack('تم نسخ رقم الهاتف 01067322605 للحافظة ✓');
    } else {
      Clipboard.setData(ClipboardData(text: urlString));
      context.showSnack('تم نسخ الرابط للحافظة ✓');
    }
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
            'حجم الصورة يتجاوز الحد الأقصى (5 ميجابايت)',
            'Image exceeds the 5 MB limit',
          ),
          isError: true,
        );
        return;
      }
      if (!mounted) return;
      setState(() {
        _attachmentBytes = bytes;
        _attachmentFileName = picked.name;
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

  Future<void> _sendTicket() async {
    if (_isSending) return;
    final subject = _subjectController.text.trim();
    final text = _messageController.text.trim();
    if (subject.length < 3) {
      context.showSnack(
        context.tr(
          'يرجى كتابة عنوان واضح للمشكلة أو الاستفسار (٣ أحرف على الأقل)',
          'Please enter a ticket subject (at least 3 chars)',
        ),
        isError: true,
      );
      return;
    }
    if (text.length < 2) {
      context.showSnack(
        context.tr(
          'يرجى كتابة تفاصيل رسالتك أولاً',
          'Please enter your message first',
        ),
        isError: true,
      );
      return;
    }

    setState(() => _isSending = true);
    try {
      final profile = ref.read(currentProfileProvider);
      final fbUser = Firebase.apps.isNotEmpty
          ? ref.read(firebaseAuthProvider).currentUser
          : null;
      final uid = profile?.id ?? fbUser?.uid;

      if (uid == null || uid.isEmpty) {
        if (!mounted) return;
        setState(() => _isSending = false);
        context.showSnack(
          context.tr(
            'يرجى تسجيل الدخول لإرسال تذكرة دعم ومتابعة الردود',
            'Please sign in to submit a support ticket',
          ),
          isError: true,
        );
        return;
      }

      final svc = ref.read(supportServiceProvider);
      _pendingClientRequestId ??= svc.newClientRequestId();

      final roleStr =
          profile?.role == UserRole.vendor ? 'vendor' : 'customer';
      final userName = profile?.name ?? fbUser?.displayName ?? 'مستخدم ست الكل';
      final userEmail = profile?.email ?? fbUser?.email;

      final res = await svc.createTicketWithResult(
        userId: uid,
        userRole: roleStr,
        userName: userName,
        userEmail: userEmail,
        category: _category,
        priority: _priority,
        subject: subject,
        orderId: _selectedOrderId,
        initialMessage: text,
        pendingAttachmentBytes: _attachmentBytes,
        pendingAttachmentFileName: _attachmentFileName,
        clientRequestId: _pendingClientRequestId,
        queueIfOffline: true,
      );

      if (!mounted) return;
      setState(() => _isSending = false);

      if (res.ok && res.ticket != null) {
        _subjectController.clear();
        _messageController.clear();
        setState(() {
          _selectedOrderId = null;
          _attachmentBytes = null;
          _attachmentFileName = null;
          _pendingClientRequestId = null;
          _priority = TicketPriority.normal;
        });
        context.showSnack(
          context.tr(
            'تم حفظ التذكرة (${res.ticket!.displayCode}) وإرسالها لصندوق الدعم ✓',
            'Ticket ${res.ticket!.displayCode} saved & sent to Support Inbox ✓',
          ),
        );
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => TicketConversationScreen(ticketId: res.ticket!.id),
          ),
        );
      } else if (res.queuedOffline) {
        _subjectController.clear();
        _messageController.clear();
        setState(() {
          _selectedOrderId = null;
          _attachmentBytes = null;
          _attachmentFileName = null;
          _pendingClientRequestId = null;
        });
        ref.read(supportOutboxRefreshProvider.notifier).state++;
        context.showSnack(
          context.tr(
            'تم حفظ التذكرة محلياً لعدم توفر اتصال. يمكنك إعادة المحاولة فور عودة الإنترنت.',
            'Saved offline in retry queue. Retry anytime when back online.',
          ),
        );
      } else {
        context.showSnack(
          context.tr(
            'تعذر حفظ التذكرة (${res.errorMessage ?? 'خطأ غير متوقع'})، اضغط إرسال لإعادة المحاولة بأمان',
            'Failed to save ticket. Tap Send to safely retry.',
          ),
          isError: true,
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isSending = false);
        context.showSnack(
          context.tr('تعذر إرسال التذكرة حالياً', 'Failed to send ticket'),
          isError: true,
        );
      }
    }
  }

  Future<void> _retryOutboxItem(SupportOutboxItem item) async {
    final res = await ref.read(supportServiceProvider).retryOutboxItem(item);
    ref.read(supportOutboxRefreshProvider.notifier).state++;
    if (!mounted) return;
    context.showSnack(
      res.ok
          ? context.tr('تم إرسال الرسالة المحفوظة بنجاح ✓',
              'Queued item sent successfully ✓')
          : context.tr('لا يزال الاتصال ضعيفاً، تم الاحتفاظ بالمسودة',
              'Still unable to send; preserved in retry queue'),
      isError: !res.ok,
    );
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

  Color _priorityColor(TicketPriority p) {
    switch (p) {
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

  String _formatShortDate(DateTime dt) {
    final d = dt.toLocal();
    return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')} • ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    debugPrint('>>> [SupportScreen] build() REACHED! <<<');
    final isAr = context.isAr;
    final profile = ref.watch(currentProfileProvider);
    final ticketsAsync = ref.watch(mySupportTicketsProvider);
    final isOnline = ref.watch(firebaseOnlineProvider).asData?.value ?? true;
    final outboxItems = ref.watch(mySupportOutboxProvider);
    final currentLimit = ref.watch(myTicketsLimitProvider);
    final hasFirebase = Firebase.apps.isNotEmpty;

    final orderOptions = <({String id, String label})>[];
    if (profile != null && hasFirebase) {
      if (profile.role == UserRole.vendor) {
        final vOrders =
            ref.watch(vendorOrdersListProvider).asData?.value ?? const [];
        for (final o in vOrders.take(15)) {
          orderOptions.add((
            id: o.id,
            label:
                '#${o.orderNumber ?? o.id} (${o.totalAmount.toStringAsFixed(0)} ${context.tr('ج.م', 'EGP')})',
          ));
        }
      } else {
        final cOrders =
            ref.watch(customerOrdersProvider).asData?.value ?? const [];
        for (final o in cOrders.take(15)) {
          orderOptions.add((
            id: o.id,
            label:
                '#${o.orderNumber ?? o.id} (${o.totalAmount.toStringAsFixed(0)} ${context.tr('ج.م', 'EGP')})',
          ));
        }
      }
    }
    if (_selectedOrderId != null &&
        !orderOptions.any((o) => o.id == _selectedOrderId)) {
      orderOptions.insert(0, (
        id: _selectedOrderId!,
        label: '#$_selectedOrderId',
      ));
    }

    return Scaffold(
      backgroundColor: context.scaffoldBg,
      appBar: AppBar(
        title: Text(context.tr('مركز المساعدة والدعم الفني', 'Help & Support')),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: context.tr('رجوع', 'Back'),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!isOnline)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.warning.withValues(alpha: 0.14),
                  borderRadius: AppRadius.card,
                  border: Border.all(
                      color: AppColors.warning.withValues(alpha: 0.45)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.cloud_off_rounded,
                        color: AppColors.warning, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        context.tr(
                          'أنتِ غير متصلة بالإنترنت — سيتم حفظ الرسائل والتذاكر بأمان لإعادة المحاولة.',
                          'Offline mode — tickets and replies are queued safely for retry.',
                        ),
                        style: AppTypography.bodySmall
                            .copyWith(color: context.textPrimary),
                      ),
                    ),
                  ],
                ),
              ),

            // Top Hero Card
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [AppColors.primary, AppColors.primaryDark],
                  begin: Alignment.topRight,
                  end: Alignment.bottomLeft,
                ),
                borderRadius: AppRadius.card,
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black12,
                    blurRadius: 10,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.support_agent_rounded,
                      color: Colors.white,
                      size: 36,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.tr(
                            'فريق خدمة عملاء ست الكل',
                            'Set El Kol Support Team',
                          ),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          context.tr(
                            'تواصلي مع إدارة ست الكل مباشرة داخل التطبيق وتابعي حالة تذاكرك والردود لحظة بلحظة 🍲',
                            'Contact Set El Kol Admin directly in-app and track live ticket replies 🍲',
                          ),
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.9),
                            fontSize: 12,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            if (outboxItems.isNotEmpty) ...[
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 18),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: context.cardBg,
                  borderRadius: AppRadius.card,
                  border: Border.all(
                      color: AppColors.warning.withValues(alpha: 0.5)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr(
                        'عناصر بانتظار إعادة الإرسال (${outboxItems.length})',
                        'Pending Offline Retry (${outboxItems.length})',
                      ),
                      style: AppTypography.titleSmall.copyWith(
                        color: AppColors.warning,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...outboxItems.map(
                      (item) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                item.subject ?? item.message,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.bodySmall
                                    .copyWith(color: context.textPrimary),
                              ),
                            ),
                            TextButton(
                              onPressed: () => _retryOutboxItem(item),
                              child: Text(
                                context.tr('إعادة المحاولة', 'Retry'),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline, size: 18),
                              onPressed: () async {
                                await ref
                                    .read(supportServiceProvider)
                                    .removeOutboxItem(item.localId);
                                ref
                                    .read(supportOutboxRefreshProvider.notifier)
                                    .state++;
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // ── In-App Ticket Composer ───────────────────────────────────────
            Container(
              padding: const EdgeInsets.all(16),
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
                      const Icon(Icons.edit_note_rounded,
                          color: AppColors.primary, size: 22),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          context.tr(
                            'إرسال تذكرة أو شكوى للإدارة',
                            'Submit Ticket to Admin Support Inbox',
                          ),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: context.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (profile != null) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.08),
                            borderRadius: AppRadius.chip,
                          ),
                          child: Text(
                            '${profile.name} (${profile.role == UserRole.vendor ? context.tr('طاهية', 'Vendor') : context.tr('عميل', 'Customer')})',
                            style: AppTypography.labelSmall.copyWith(
                              color: AppColors.primary,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        if (profile.email != null && profile.email!.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: context.surfaceSubtle,
                              borderRadius: AppRadius.chip,
                            ),
                            child: Text(
                              profile.email!,
                              style: AppTypography.labelSmall
                                  .copyWith(color: context.textSecondary),
                            ),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  Text(
                    context.tr('نوع الاستفسار / الشكوى', 'Category'),
                    style: AppTypography.labelMedium
                        .copyWith(color: context.textSecondary),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: SupportCategory.values.map((cat) {
                      final selected = _category == cat;
                      return ChoiceChip(
                        label: Text(cat.label(isAr)),
                        selected: selected,
                        selectedColor:
                            AppColors.primary.withValues(alpha: 0.18),
                        onSelected: (_) => setState(() => _category = cat),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    context.tr('درجة الأولوية', 'Priority'),
                    style: AppTypography.labelMedium
                        .copyWith(color: context.textSecondary),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: TicketPriority.values.map((prio) {
                      final selected = _priority == prio;
                      final pColor = _priorityColor(prio);
                      return ChoiceChip(
                        label: Text(prio.label(isAr)),
                        selected: selected,
                        selectedColor: pColor.withValues(alpha: 0.18),
                        labelStyle: TextStyle(
                          color: selected ? pColor : context.textPrimary,
                          fontWeight:
                              selected ? FontWeight.bold : FontWeight.normal,
                        ),
                        onSelected: (_) => setState(() => _priority = prio),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  if (orderOptions.isNotEmpty) ...[
                    DropdownButtonFormField<String?>(
                      isExpanded: true,
                      value: _selectedOrderId,
                      decoration: InputDecoration(
                        labelText: context.tr(
                            'رقم الطلب المرتبط (اختياري)',
                            'Related Order (Optional)'),
                        filled: true,
                        fillColor: context.inputBg,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: context.borderCol),
                        ),
                      ),
                      items: [
                        DropdownMenuItem<String?>(
                          value: null,
                          child: Text(
                              context.tr('بدون طلب محدد', 'No specific order')),
                        ),
                        ...orderOptions.map(
                          (o) => DropdownMenuItem<String?>(
                            value: o.id,
                            child: Text(o.label, overflow: TextOverflow.ellipsis),
                          ),
                        ),
                      ],
                      onChanged: (val) => setState(() => _selectedOrderId = val),
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextField(
                    controller: _subjectController,
                    style: TextStyle(color: context.textPrimary),
                    decoration: InputDecoration(
                      labelText: context.tr('موضوع التذكرة *', 'Subject *'),
                      hintText: context.tr(
                        'مثال: تأخر في توصيل الطلب أو استفسار عن التحويل',
                        'e.g. Delayed order or payment question',
                      ),
                      hintStyle:
                          TextStyle(fontSize: 12.5, color: context.textMuted),
                      filled: true,
                      fillColor: context.inputBg,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: context.borderCol),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _messageController,
                    maxLines: 3,
                    style: TextStyle(color: context.textPrimary),
                    decoration: InputDecoration(
                      labelText: context.tr('تفاصيل الرسالة *', 'Message *'),
                      hintText: context.tr(
                        'اكتب تفاصيل استفسارك أو مشكلتك هنا وسيصل فوراً لصندوق الدعم...',
                        'Write full details; delivered directly to the Admin Inbox...',
                      ),
                      hintStyle:
                          TextStyle(fontSize: 12.5, color: context.textMuted),
                      filled: true,
                      fillColor: context.inputBg,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: context.borderCol),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _isSending ? null : _pickAttachment,
                        style: OutlinedButton.styleFrom(
                          minimumSize: Size.zero,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                        ),
                        icon: const Icon(Icons.add_photo_alternate_outlined,
                            size: 18),
                        label: Text(
                          context.tr('إرفاق صورة / لقطة شاشة', 'Attach Screenshot'),
                        ),
                      ),
                      if (_attachmentBytes != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: context.surfaceSubtle,
                            borderRadius: AppRadius.chip,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: Image.memory(
                                  _attachmentBytes!,
                                  width: 32,
                                  height: 32,
                                  fit: BoxFit.cover,
                                ),
                              ),
                              const SizedBox(width: 6),
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 140),
                                child: Text(
                                  _attachmentFileName ?? 'image.jpg',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.labelSmall
                                      .copyWith(color: context.textSecondary),
                                ),
                              ),
                              IconButton(
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(),
                                icon: const Icon(Icons.close, size: 16),
                                onPressed: () => setState(() {
                                  _attachmentBytes = null;
                                  _attachmentFileName = null;
                                }),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _isSending ? null : _sendTicket,
                      icon: _isSending
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.send, size: 16),
                      label: Text(_isSending
                          ? context.tr('جاري الحفظ والإرسال...', 'Sending...')
                          : context.tr('إرسال الاستفسار', 'Send Ticket')),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            // ── User Ticket History & In-App Conversations ─────────────────────
            Text(
              context.tr('تذاكري ومحادثات الدعم', 'My Support Tickets'),
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: context.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _ticketSearchController,
              onChanged: (v) => setState(() => _ticketQuery = v),
              style: TextStyle(color: context.textPrimary),
              decoration: InputDecoration(
                hintText: context.tr(
                  'بحث برقم التذكرة أو رقم الطلب أو الموضوع...',
                  'Search ticket ID, order ID, or subject...',
                ),
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: context.cardBg,
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: AppRadius.input,
                  borderSide: BorderSide(color: context.borderCol),
                ),
              ),
            ),
            const SizedBox(height: 10),
            ticketsAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: AppLoadingSpinner()),
              ),
              error: (e, _) => AppErrorWidget(
                message: context.tr(
                    'تعذر تحميل تذاكر الدعم', 'Failed to load tickets'),
              ),
              data: (tickets) {
                final q = _ticketQuery.trim().toLowerCase();
                final filtered = q.isEmpty
                    ? tickets
                    : tickets.where((t) {
                        final hay = [
                          t.displayCode,
                          t.id,
                          t.subject,
                          t.orderId ?? '',
                        ].join(' ').toLowerCase();
                        return hay.contains(q);
                      }).toList();

                if (filtered.isEmpty) {
                  return Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: context.cardBg,
                      borderRadius: AppRadius.card,
                      border: Border.all(color: context.borderCol),
                    ),
                    child: Text(
                      context.tr(
                        'لا توجد تذاكر دعم مسجلة بعد. عند إرسال رسالة ستظهر محادثتك وردود الإدارة هنا.',
                        'No support tickets yet. Submitted tickets and Admin replies appear here.',
                      ),
                      style: AppTypography.bodySmall
                          .copyWith(color: context.textSecondary),
                    ),
                  );
                }

                return Column(
                  children: [
                    ...filtered.map((t) {
                      final sColor = _statusColor(t.status);
                      final pColor = _priorityColor(t.priority);
                      return InkWell(
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                TicketConversationScreen(ticketId: t.id),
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
                              color: t.unreadByUser > 0
                                  ? AppColors.primary
                                  : context.borderCol,
                              width: t.unreadByUser > 0 ? 1.5 : 1,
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
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: sColor.withValues(alpha: 0.14),
                                      borderRadius: AppRadius.chip,
                                    ),
                                    child: Text(
                                      t.status.label(isAr),
                                      style: AppTypography.labelSmall.copyWith(
                                        color: sColor,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  Chip(
                                    visualDensity: VisualDensity.compact,
                                    label: Text(
                                      t.category.label(isAr),
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: pColor.withValues(alpha: 0.14),
                                      borderRadius: AppRadius.chip,
                                    ),
                                    child: Text(
                                      t.priority.label(isAr),
                                      style: TextStyle(
                                        color: pColor,
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  if (t.orderId != null &&
                                      t.orderId!.isNotEmpty)
                                    Chip(
                                      visualDensity: VisualDensity.compact,
                                      label: Text(
                                        '#${t.orderId}',
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                    ),
                                  if (t.isOverdue)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: AppColors.error
                                            .withValues(alpha: 0.14),
                                        borderRadius: AppRadius.chip,
                                      ),
                                      child: Text(
                                        context.tr('متأخرة SLA', 'Overdue'),
                                        style: const TextStyle(
                                          color: AppColors.error,
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  if (t.attachmentCount > 0)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: context.surfaceSubtle,
                                        borderRadius: AppRadius.chip,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.attach_file_rounded,
                                              size: 12,
                                              color: context.textSecondary),
                                          const SizedBox(width: 2),
                                          Text(
                                            '${t.attachmentCount}',
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: context.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  if (t.unreadByUser > 0)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: AppColors.primary,
                                        borderRadius: AppRadius.chip,
                                      ),
                                      child: Text(
                                        context.tr(
                                          'رد جديد من الإدارة (${t.unreadByUser})',
                                          '${t.unreadByUser} New Admin Reply',
                                        ),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              if (t.lastMessage != null &&
                                  t.lastMessage!.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  '${t.lastSenderIsAdmin ? context.tr('رد الإدارة: ', 'Admin: ') : ''}${t.lastMessage}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.bodySmall
                                      .copyWith(color: context.textSecondary),
                                ),
                              ],
                              const SizedBox(height: 6),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      _formatShortDate(t.updatedAt),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTypography.labelSmall
                                          .copyWith(color: context.textMuted),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    context.tr('فتح المحادثة ›', 'Open Chat ›'),
                                    style: AppTypography.labelSmall.copyWith(
                                      color: AppColors.primary,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                    if (tickets.length >= currentLimit)
                      OutlinedButton.icon(
                        onPressed: () {
                          ref.read(myTicketsLimitProvider.notifier).state =
                              currentLimit + 20;
                        },
                        icon: const Icon(Icons.expand_more_rounded),
                        label: Text(
                          context.tr('تحميل تذاكر أقدم', 'Load More Tickets'),
                        ),
                      ),
                  ],
                );
              },
            ),

            const SizedBox(height: 24),

            Text(
              context.tr('الأسئلة الشائعة 💡', 'Frequently Asked Questions'),
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: context.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            _buildFaqItem(
              context,
              context.tr(
                'هل يمكنني الطلب من أكثر من مطبخ في نفس الوقت؟',
                'Can I order from multiple kitchens at once?',
              ),
              context.tr(
                'نعم بالتأكيد! يتيح لك تطبيق ست الكل إضافة وجبات منزلية متنوعة من أي طاهية، وإتمام الدفع في عملية واحدة بسهولة.',
                'Yes! You can add homemade meals from multiple kitchens in one checkout.',
              ),
            ),
            _buildFaqItem(
              context,
              context.tr(
                'ما هي طرق الدفع المتاحة في التطبيق؟',
                'What payment methods are supported?',
              ),
              context.tr(
                'نوفر الدفع نقداً عند الاستلام (كاش)، وتحويل إنستاباي InstaPay، ومحافظ فودافون كاش.',
                'We support Cash on Delivery, InstaPay transfers, and Vodafone Cash.',
              ),
            ),
            _buildFaqItem(
              context,
              context.tr(
                'كيف أتابع حالة طلبي؟',
                'How do I track my order?',
              ),
              context.tr(
                'من شاشة تتبع الطلب يمكنك متابعة مراحل التحضير والتوصيل والموقع على الخريطة مباشرة.',
                'Use the Order Tracking screen to follow real-time preparation status and map locations.',
              ),
            ),
            _buildFaqItem(
              context,
              context.tr(
                'كيف أنضم كطاهية منزلية وأبدأ البيع؟',
                'How can I join as a Home Chef?',
              ),
              context.tr(
                'من صفحة حسابك اضغطي على التبديل لطاهية منزلية وسجلي بيانات مطبخك للبدء.',
                'Open your Profile tab and select Become a Vendor to set up your kitchen.',
              ),
            ),

            const SizedBox(height: 20),

            // Quick Hotline & Official Identity Reference
            Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: context.cardBg,
                      borderRadius: AppRadius.card,
                      border: Border.all(color: context.borderCol),
                    ),
                    child: Column(
                      children: [
                        const Icon(Icons.phone_in_talk_rounded,
                            color: Colors.green, size: 28),
                        const SizedBox(height: 8),
                        Text(
                          context.tr('اتصال هاتفي', 'Phone Call'),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: context.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text('01067322605',
                            style: TextStyle(
                                fontSize: 12, color: context.textSecondary)),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                            onPressed: () => _launchUrlSafe('tel:01067322605'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.green,
                              foregroundColor: Colors.white,
                              minimumSize: const Size(0, 40),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 8),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            child: Text(
                              context.tr('اتصل الآن', 'Call Now'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: context.cardBg,
                      borderRadius: AppRadius.card,
                      border: Border.all(color: context.borderCol),
                    ),
                    child: Column(
                      children: [
                        const Icon(Icons.chat_rounded,
                            color: Color(0xFF25D366), size: 28),
                        const SizedBox(height: 8),
                        Text(
                          context.tr('محادثة واتساب', 'WhatsApp Chat'),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: context.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text('01067322605',
                            style: TextStyle(
                                fontSize: 12, color: context.textSecondary)),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                            onPressed: () =>
                                _launchUrlSafe('https://wa.me/201067322605'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF25D366),
                              foregroundColor: Colors.white,
                              minimumSize: const Size(0, 40),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 8),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            child: Text(
                              context.tr('شات واتساب', 'WhatsApp'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 12),
            Center(
              child: Text(
                'setelkol.support@gmail.com',
                style: AppTypography.labelSmall
                    .copyWith(color: context.textMuted),
              ),
            ),
            const SizedBox(height: 28),
          ],
        ),
      ),
    );
  }

  Widget _buildFaqItem(BuildContext context, String question, String answer) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: context.cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.borderCol),
      ),
      child: ExpansionTile(
        title: Text(
          question,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.bold,
            color: context.textPrimary,
          ),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        children: [
          Text(
            answer,
            style: TextStyle(
              fontSize: 12,
              color: context.textSecondary,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}
