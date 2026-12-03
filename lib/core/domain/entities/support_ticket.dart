import 'package:equatable/equatable.dart';
import 'order_model.dart';

enum TicketStatus {
  open,
  inProgress,
  resolved,
  closed;

  static TicketStatus fromString(String val) {
    switch (val.toLowerCase()) {
      case 'in_progress':
      case 'inprogress':
        return TicketStatus.inProgress;
      case 'resolved':
        return TicketStatus.resolved;
      case 'closed':
        return TicketStatus.closed;
      default:
        return TicketStatus.open;
    }
  }

  String get dbValue {
    switch (this) {
      case TicketStatus.open:
        return 'open';
      case TicketStatus.inProgress:
        return 'in_progress';
      case TicketStatus.resolved:
        return 'resolved';
      case TicketStatus.closed:
        return 'closed';
    }
  }

  String get arabicLabel {
    switch (this) {
      case TicketStatus.open:
        return 'مفتوحة';
      case TicketStatus.inProgress:
        return 'قيد المعالجة';
      case TicketStatus.resolved:
        return 'تم الحل';
      case TicketStatus.closed:
        return 'مغلقة';
    }
  }

  String label(bool isAr) {
    if (isAr) return arabicLabel;
    switch (this) {
      case TicketStatus.open:
        return 'Open';
      case TicketStatus.inProgress:
        return 'In Progress';
      case TicketStatus.resolved:
        return 'Resolved';
      case TicketStatus.closed:
        return 'Closed';
    }
  }
}

enum TicketPriority {
  low,
  normal,
  high,
  critical;

  /// Legacy aliases preserved for existing tests/callers.
  static const TicketPriority medium = normal;
  static const TicketPriority urgent = critical;

  static TicketPriority fromString(String? val) {
    switch ((val ?? 'normal').trim().toLowerCase()) {
      case 'low':
        return TicketPriority.low;
      case 'high':
        return TicketPriority.high;
      case 'critical':
      case 'urgent':
        return TicketPriority.critical;
      case 'normal':
      case 'medium':
      default:
        return TicketPriority.normal;
    }
  }

  String get dbValue => name;

  String get arabicLabel {
    switch (this) {
      case TicketPriority.low:
        return 'منخفضة';
      case TicketPriority.normal:
        return 'عادية';
      case TicketPriority.high:
        return 'عالية';
      case TicketPriority.critical:
        return 'حرجة 🔥';
    }
  }

  String label(bool isAr) {
    if (isAr) return arabicLabel;
    switch (this) {
      case TicketPriority.low:
        return 'Low';
      case TicketPriority.normal:
        return 'Normal';
      case TicketPriority.high:
        return 'High';
      case TicketPriority.critical:
        return 'Critical';
    }
  }
}

enum SupportCategory {
  orderIssue,
  payment,
  complaint,
  account,
  vendorSupport,
  general;

  static SupportCategory fromString(String? val) {
    switch ((val ?? '').toLowerCase()) {
      case 'order_issue':
      case 'orderissue':
      case 'orders':
        return SupportCategory.orderIssue;
      case 'payment':
      case 'payments':
        return SupportCategory.payment;
      case 'complaint':
        return SupportCategory.complaint;
      case 'account':
        return SupportCategory.account;
      case 'vendor_support':
      case 'vendorsupport':
        return SupportCategory.vendorSupport;
      default:
        return SupportCategory.general;
    }
  }

  String get dbValue {
    switch (this) {
      case SupportCategory.orderIssue:
        return 'order_issue';
      case SupportCategory.payment:
        return 'payment';
      case SupportCategory.complaint:
        return 'complaint';
      case SupportCategory.account:
        return 'account';
      case SupportCategory.vendorSupport:
        return 'vendor_support';
      case SupportCategory.general:
        return 'general';
    }
  }

  String label(bool isAr) {
    switch (this) {
      case SupportCategory.orderIssue:
        return isAr ? 'مشكلة في طلب' : 'Order Issue';
      case SupportCategory.payment:
        return isAr ? 'الدفع والتحويلات' : 'Payments';
      case SupportCategory.complaint:
        return isAr ? 'شكوى' : 'Complaint';
      case SupportCategory.account:
        return isAr ? 'الحساب والبيانات' : 'Account';
      case SupportCategory.vendorSupport:
        return isAr ? 'دعم المطابخ والمنيو' : 'Vendor / Kitchen';
      case SupportCategory.general:
        return isAr ? 'استفسار عام' : 'General Inquiry';
    }
  }
}

class SupportOrderContext {
  const SupportOrderContext({
    this.orderNumber,
    this.productName,
    this.orderItemsSummary,
    this.vendorName,
  });

  final String? orderNumber;
  final String? productName;
  final String? orderItemsSummary;
  final String? vendorName;

  bool get hasAny =>
      (productName != null && productName!.isNotEmpty) ||
      (orderNumber != null && orderNumber!.isNotEmpty) ||
      (vendorName != null && vendorName!.isNotEmpty);
}

class SupportTicket extends Equatable {
  const SupportTicket({
    required this.id,
    this.ticketNumber,
    required this.userId,
    this.userRole = 'customer',
    this.userName,
    this.userEmail,
    this.category = SupportCategory.general,
    required this.subject,
    this.orderId,
    this.orderNumber,
    this.productId,
    this.productName,
    this.orderItemsSummary,
    this.vendorId,
    this.vendorName,
    this.status = TicketStatus.open,
    this.priority = TicketPriority.normal,
    this.assignedAdminId,
    this.assignedAdminName,
    this.assignedAdminEmail,
    this.assignedAt,
    required this.createdAt,
    required this.updatedAt,
    this.resolvedAt,
    this.firstResponseAt,
    this.firstResponseMs,
    this.resolutionTimeMs,
    this.firstResponseDueAt,
    this.resolutionDueAt,
    this.slaDueAt,
    this.lastAdminReplyAt,
    this.lastUserReplyAt,
    this.lastMessage,
    this.lastSenderIsAdmin = false,
    this.unreadByAdmin = 0,
    this.unreadByUser = 0,
    this.attachmentCount = 0,
    this.lastAttachmentUrl,
    this.clientRequestId,
  });

  final String id;
  final String? ticketNumber;
  final String userId;
  final String userRole; // 'customer' | 'vendor'
  final String? userName;
  final String? userEmail;
  final SupportCategory category;
  final String subject;
  final String? orderId;
  final String? orderNumber;
  final String? productId;
  final String? productName;
  final String? orderItemsSummary;
  final String? vendorId;
  final String? vendorName;
  final TicketStatus status;
  final TicketPriority priority;
  final String? assignedAdminId;
  final String? assignedAdminName;
  final String? assignedAdminEmail;
  final DateTime? assignedAt;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? resolvedAt;
  final DateTime? firstResponseAt;
  final int? firstResponseMs;
  final int? resolutionTimeMs;
  final DateTime? firstResponseDueAt;
  final DateTime? resolutionDueAt;
  final DateTime? slaDueAt;
  final DateTime? lastAdminReplyAt;
  final DateTime? lastUserReplyAt;
  final String? lastMessage;
  final bool lastSenderIsAdmin;
  final int unreadByAdmin;
  final int unreadByUser;
  final int attachmentCount;
  final String? lastAttachmentUrl;
  final String? clientRequestId;

  static Duration defaultFirstResponseSla(TicketPriority priority) {
    switch (priority) {
      case TicketPriority.critical:
        return const Duration(minutes: 15);
      case TicketPriority.high:
        return const Duration(hours: 1);
      case TicketPriority.normal:
        return const Duration(hours: 4);
      case TicketPriority.low:
        return const Duration(hours: 12);
    }
  }

  static Duration defaultResolutionSla(TicketPriority priority) {
    switch (priority) {
      case TicketPriority.critical:
        return const Duration(hours: 2);
      case TicketPriority.high:
        return const Duration(hours: 6);
      case TicketPriority.normal:
        return const Duration(hours: 24);
      case TicketPriority.low:
        return const Duration(hours: 48);
    }
  }

  bool get isResolved =>
      status == TicketStatus.resolved || status == TicketStatus.closed;

  DateTime get effectiveFirstResponseDue =>
      firstResponseDueAt ?? createdAt.add(defaultFirstResponseSla(priority));

  DateTime get effectiveResolutionDue =>
      resolutionDueAt ?? createdAt.add(defaultResolutionSla(priority));

  Duration? get firstResponseDuration {
    if (firstResponseMs != null && firstResponseMs! >= 0) {
      return Duration(milliseconds: firstResponseMs!);
    }
    if (firstResponseAt != null) {
      final diff = firstResponseAt!.difference(createdAt);
      return diff.isNegative ? Duration.zero : diff;
    }
    return null;
  }

  Duration? get resolutionDuration {
    if (resolutionTimeMs != null && resolutionTimeMs! >= 0) {
      return Duration(milliseconds: resolutionTimeMs!);
    }
    if (resolvedAt != null) {
      final diff = resolvedAt!.difference(createdAt);
      return diff.isNegative ? Duration.zero : diff;
    }
    return null;
  }

  bool isOverdueAt(DateTime now) {
    if (isResolved) return false;
    if (firstResponseAt == null && now.isAfter(effectiveFirstResponseDue)) {
      return true;
    }
    if (now.isAfter(effectiveResolutionDue)) {
      return true;
    }
    if (slaDueAt != null && now.isAfter(slaDueAt!)) {
      return true;
    }
    return false;
  }

  bool get isOverdue => isOverdueAt(DateTime.now());

  static String formatDuration(Duration? d, {required bool isAr}) {
    if (d == null) return isAr ? '—' : '—';
    final mins = d.inMinutes;
    if (mins < 1) return isAr ? 'أقل من دقيقة' : '< 1m';
    if (mins < 60) return isAr ? '$mins د' : '${mins}m';
    final hrs = d.inHours;
    final remMins = mins % 60;
    if (hrs < 24) {
      return remMins == 0
          ? (isAr ? '$hrs س' : '${hrs}h')
          : (isAr ? '$hrs س $remMins د' : '${hrs}h ${remMins}m');
    }
    final days = d.inDays;
    final remHrs = hrs % 24;
    return remHrs == 0
        ? (isAr ? '$days ي' : '${days}d')
        : (isAr ? '$days ي $remHrs س' : '${days}d ${remHrs}h');
  }

  String get displayCode =>
      ticketNumber != null && ticketNumber!.isNotEmpty
          ? ticketNumber!
          : 'TKT-${id.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').padRight(6, '0').substring(0, 6).toUpperCase()}';

  static bool isGenericMealLabel(String? raw) {
    final norm = (raw ?? '').trim().toLowerCase();
    return norm.isEmpty ||
        norm == 'meal' ||
        norm == 'meals' ||
        norm == 'homemade meal' ||
        norm == 'item' ||
        norm == 'items' ||
        norm == 'وجبة' ||
        norm == 'وجبة بيتي' ||
        norm == 'الوجبة' ||
        norm == 'أكلة';
  }

  static List<({String? productId, String productName, int quantity})>
      extractOrderItems(OrderModel? order) {
    if (order == null || order.items.isEmpty) return const [];
    final out = <({String? productId, String productName, int quantity})>[];
    for (final item in order.items) {
      final rawName = (item['product_name'] ??
              item['product_name_snapshot'] ??
              item['name'] ??
              item['title'] ??
              '')
          .toString()
          .trim();
      if (rawName.isEmpty || isGenericMealLabel(rawName)) continue;
      final qty = (item['quantity'] as num?)?.toInt() ?? 1;
      final pid = item['product_id']?.toString().trim();
      out.add((
        productId: (pid != null && pid.isNotEmpty) ? pid : null,
        productName: rawName,
        quantity: qty > 0 ? qty : 1,
      ));
    }
    return out;
  }

  static String? formatOrderItemsLabel(OrderModel? order) {
    final items = extractOrderItems(order);
    if (items.isEmpty) return null;
    if (items.length == 1) {
      final it = items.first;
      return it.quantity > 1
          ? '${it.quantity}x ${it.productName}'
          : it.productName;
    }
    return items
        .map((it) =>
            it.quantity > 1 ? '${it.quantity}x ${it.productName}' : it.productName)
        .join('، ');
  }

  /// Resolves real product, order number, and vendor details from the ticket snapshot
  /// and falls back cleanly to the linked [OrderModel] for legacy/incomplete tickets.
  SupportOrderContext resolveOrderContext({
    OrderModel? linkedOrder,
    String? fallbackVendorName,
  }) {
    final resolvedOrderNum = (orderNumber != null && orderNumber!.trim().isNotEmpty)
        ? orderNumber!.trim()
        : (linkedOrder?.orderNumber != null &&
                linkedOrder!.orderNumber!.trim().isNotEmpty)
            ? linkedOrder.orderNumber!.trim()
            : (orderId != null && orderId!.trim().isNotEmpty
                ? orderId!.trim()
                : null);

    final orderSummary = (orderItemsSummary != null &&
            orderItemsSummary!.trim().isNotEmpty &&
            !isGenericMealLabel(orderItemsSummary))
        ? orderItemsSummary!.trim()
        : formatOrderItemsLabel(linkedOrder);

    String? resolvedProduct;
    if (productName != null &&
        productName!.trim().isNotEmpty &&
        !isGenericMealLabel(productName)) {
      resolvedProduct = productName!.trim();
    } else if (orderSummary != null && orderSummary.isNotEmpty) {
      resolvedProduct = orderSummary;
    }

    final resolvedVendor = (vendorName != null && vendorName!.trim().isNotEmpty)
        ? vendorName!.trim()
        : (linkedOrder?.vendorName != null &&
                linkedOrder!.vendorName!.trim().isNotEmpty)
            ? linkedOrder.vendorName!.trim()
            : (fallbackVendorName != null && fallbackVendorName.trim().isNotEmpty
                ? fallbackVendorName.trim()
                : null);

    return SupportOrderContext(
      orderNumber: resolvedOrderNum,
      productName: resolvedProduct,
      orderItemsSummary: orderSummary,
      vendorName: resolvedVendor,
    );
  }

  factory SupportTicket.fromJson(Map<String, dynamic> json) {
    return SupportTicket(
      id: json['id']?.toString() ?? '',
      ticketNumber: json['ticket_number']?.toString(),
      userId: json['user_id']?.toString() ?? '',
      userRole: (json['user_role']?.toString() ?? 'customer').toLowerCase(),
      userName: (json['profiles'] is Map
              ? (json['profiles'] as Map)['full_name']?.toString()
              : null) ??
          json['user_name']?.toString(),
      userEmail: (json['profiles'] is Map
              ? (json['profiles'] as Map)['email']?.toString()
              : null) ??
          json['user_email']?.toString(),
      category: SupportCategory.fromString(json['category']?.toString()),
      subject: json['subject']?.toString() ?? '',
      orderId: json['order_id']?.toString().trim().isEmpty == true
          ? null
          : json['order_id']?.toString(),
      orderNumber: json['order_number']?.toString().trim().isEmpty == true
          ? null
          : json['order_number']?.toString(),
      productId: json['product_id']?.toString().trim().isEmpty == true
          ? null
          : json['product_id']?.toString(),
      productName: json['product_name']?.toString().trim().isEmpty == true
          ? null
          : json['product_name']?.toString(),
      orderItemsSummary:
          json['order_items_summary']?.toString().trim().isEmpty == true
              ? null
              : json['order_items_summary']?.toString(),
      vendorId: json['vendor_id']?.toString().trim().isEmpty == true
          ? null
          : json['vendor_id']?.toString(),
      vendorName: json['vendor_name']?.toString().trim().isEmpty == true
          ? null
          : json['vendor_name']?.toString(),
      status: TicketStatus.fromString(json['status']?.toString() ?? 'open'),
      priority: TicketPriority.fromString(
          json['priority']?.toString() ?? 'normal'),
      assignedAdminId: json['assigned_admin_id']?.toString(),
      assignedAdminName: json['assigned_admin_name']?.toString(),
      assignedAdminEmail: json['assigned_admin_email']?.toString(),
      assignedAt: DateTime.tryParse(json['assigned_at']?.toString() ?? ''),
      createdAt: DateTime.tryParse(json['created_at']?.toString() ?? '') ??
          DateTime.now(),
      updatedAt: DateTime.tryParse(json['updated_at']?.toString() ?? '') ??
          DateTime.now(),
      resolvedAt: DateTime.tryParse(json['resolved_at']?.toString() ?? ''),
      firstResponseAt:
          DateTime.tryParse(json['first_response_at']?.toString() ?? ''),
      firstResponseMs: (json['first_response_ms'] as num?)?.toInt(),
      resolutionTimeMs: (json['resolution_time_ms'] as num?)?.toInt(),
      firstResponseDueAt:
          DateTime.tryParse(json['first_response_due_at']?.toString() ?? ''),
      resolutionDueAt:
          DateTime.tryParse(json['resolution_due_at']?.toString() ?? ''),
      slaDueAt: DateTime.tryParse(json['sla_due_at']?.toString() ?? ''),
      lastAdminReplyAt:
          DateTime.tryParse(json['last_admin_reply_at']?.toString() ?? ''),
      lastUserReplyAt:
          DateTime.tryParse(json['last_user_reply_at']?.toString() ?? ''),
      lastMessage: json['last_message']?.toString(),
      lastSenderIsAdmin: json['last_sender_is_admin'] == true,
      unreadByAdmin: (json['unread_by_admin'] as num?)?.toInt() ?? 0,
      unreadByUser: (json['unread_by_user'] as num?)?.toInt() ?? 0,
      attachmentCount: (json['attachment_count'] as num?)?.toInt() ?? 0,
      lastAttachmentUrl: json['last_attachment_url']?.toString(),
      clientRequestId: json['client_request_id']?.toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'ticket_number': displayCode,
      'user_id': userId,
      'user_role': userRole,
      if (userName != null) 'user_name': userName,
      if (userEmail != null) 'user_email': userEmail,
      'category': category.dbValue,
      'subject': subject,
      if (orderId != null) 'order_id': orderId,
      if (orderNumber != null) 'order_number': orderNumber,
      if (productId != null) 'product_id': productId,
      if (productName != null) 'product_name': productName,
      if (orderItemsSummary != null) 'order_items_summary': orderItemsSummary,
      if (vendorId != null) 'vendor_id': vendorId,
      if (vendorName != null) 'vendor_name': vendorName,
      'status': status.dbValue,
      'priority': priority.dbValue,
      'assigned_admin_id': assignedAdminId,
      if (assignedAdminName != null) 'assigned_admin_name': assignedAdminName,
      if (assignedAdminEmail != null) 'assigned_admin_email': assignedAdminEmail,
      if (assignedAt != null) 'assigned_at': assignedAt!.toIso8601String(),
      'last_message': lastMessage,
      'last_sender_is_admin': lastSenderIsAdmin,
      'unread_by_admin': unreadByAdmin,
      'unread_by_user': unreadByUser,
      'attachment_count': attachmentCount,
      if (lastAttachmentUrl != null) 'last_attachment_url': lastAttachmentUrl,
      if (firstResponseAt != null)
        'first_response_at': firstResponseAt!.toIso8601String(),
      if (firstResponseMs != null) 'first_response_ms': firstResponseMs,
      if (resolutionTimeMs != null) 'resolution_time_ms': resolutionTimeMs,
      if (firstResponseDueAt != null)
        'first_response_due_at': firstResponseDueAt!.toIso8601String(),
      if (resolutionDueAt != null)
        'resolution_due_at': resolutionDueAt!.toIso8601String(),
      if (slaDueAt != null) 'sla_due_at': slaDueAt!.toIso8601String(),
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
      'resolved_at': resolvedAt?.toIso8601String(),
    };
  }

  @override
  List<Object?> get props => [
        id,
        ticketNumber,
        userId,
        userRole,
        userName,
        userEmail,
        category,
        subject,
        orderId,
        orderNumber,
        productId,
        productName,
        orderItemsSummary,
        vendorId,
        vendorName,
        status,
        priority,
        assignedAdminId,
        assignedAdminName,
        assignedAdminEmail,
        assignedAt,
        createdAt,
        updatedAt,
        resolvedAt,
        firstResponseAt,
        firstResponseMs,
        resolutionTimeMs,
        firstResponseDueAt,
        resolutionDueAt,
        slaDueAt,
        lastMessage,
        lastSenderIsAdmin,
        unreadByAdmin,
        unreadByUser,
        attachmentCount,
        lastAttachmentUrl,
        clientRequestId,
      ];
}

class SupportMessage extends Equatable {
  const SupportMessage({
    required this.id,
    required this.ticketId,
    required this.senderId,
    this.senderName,
    this.senderRole = 'customer',
    required this.message,
    this.isFromAdmin = false,
    this.orderId,
    this.orderNumber,
    this.productName,
    this.vendorName,
    this.attachmentUrl,
    this.attachmentPath,
    this.clientRequestId,
    required this.createdAt,
  });

  final String id;
  final String ticketId;
  final String senderId;
  final String? senderName;
  final String senderRole;
  final String message;
  final bool isFromAdmin;
  final String? orderId;
  final String? orderNumber;
  final String? productName;
  final String? vendorName;
  final String? attachmentUrl;
  final String? attachmentPath;
  final String? clientRequestId;
  final DateTime createdAt;

  factory SupportMessage.fromJson(Map<String, dynamic> json) {
    final isAdmin = json['is_from_admin'] == true;
    return SupportMessage(
      id: json['id']?.toString() ?? '',
      ticketId: json['ticket_id']?.toString() ?? '',
      senderId: json['sender_id']?.toString() ?? '',
      senderName: (json['profiles'] is Map
              ? (json['profiles'] as Map)['full_name']?.toString()
              : null) ??
          json['sender_name']?.toString() ??
          (isAdmin ? 'فريق دعم ست الكل' : 'العميل'),
      senderRole: json['sender_role']?.toString() ??
          (isAdmin ? 'admin' : 'customer'),
      message: json['message']?.toString() ?? '',
      isFromAdmin: isAdmin,
      orderId: json['order_id']?.toString(),
      orderNumber: json['order_number']?.toString(),
      productName: json['product_name']?.toString(),
      vendorName: json['vendor_name']?.toString(),
      attachmentUrl: json['attachment_url']?.toString(),
      attachmentPath: json['attachment_path']?.toString(),
      clientRequestId: json['client_request_id']?.toString(),
      createdAt: DateTime.tryParse(json['created_at']?.toString() ?? '') ??
          DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'ticket_id': ticketId,
      'sender_id': senderId,
      if (senderName != null) 'sender_name': senderName,
      'sender_role': senderRole,
      'message': message,
      'is_from_admin': isFromAdmin,
      if (orderId != null) 'order_id': orderId,
      if (orderNumber != null) 'order_number': orderNumber,
      if (productName != null) 'product_name': productName,
      if (vendorName != null) 'vendor_name': vendorName,
      if (attachmentUrl != null) 'attachment_url': attachmentUrl,
      if (attachmentPath != null) 'attachment_path': attachmentPath,
      if (clientRequestId != null) 'client_request_id': clientRequestId,
      'created_at': createdAt.toIso8601String(),
    };
  }

  @override
  List<Object?> get props => [
        id,
        ticketId,
        senderId,
        senderName,
        senderRole,
        message,
        isFromAdmin,
        orderId,
        orderNumber,
        productName,
        vendorName,
        attachmentUrl,
        attachmentPath,
        clientRequestId,
        createdAt,
      ];
}

class AdminAuditLog extends Equatable {
  const AdminAuditLog({
    required this.id,
    required this.action,
    required this.actorUid,
    this.actorEmail,
    this.actorName,
    required this.targetType,
    required this.targetId,
    required this.summary,
    this.before,
    this.after,
    required this.timestamp,
  });

  final String id;
  final String action;
  final String actorUid;
  final String? actorEmail;
  final String? actorName;
  final String targetType;
  final String targetId;
  final String summary;
  final dynamic before;
  final dynamic after;
  final DateTime timestamp;

  factory AdminAuditLog.fromJson(Map<String, dynamic> json) {
    return AdminAuditLog(
      id: json['id']?.toString() ?? '',
      action: json['action']?.toString() ?? 'unknown',
      actorUid: json['actor_uid']?.toString() ?? '',
      actorEmail: json['actor_email']?.toString(),
      actorName: json['actor_name']?.toString(),
      targetType: json['target_type']?.toString() ?? '',
      targetId: json['target_id']?.toString() ?? '',
      summary: json['summary']?.toString() ?? '',
      before: json['before'],
      after: json['after'],
      timestamp: DateTime.tryParse(json['timestamp']?.toString() ?? '') ??
          DateTime.now(),
    );
  }

  @override
  List<Object?> get props => [
        id,
        action,
        actorUid,
        actorEmail,
        actorName,
        targetType,
        targetId,
        summary,
        timestamp,
      ];
}

class SupportOutboxItem extends Equatable {
  const SupportOutboxItem({
    required this.localId,
    required this.clientRequestId,
    required this.kind, // 'create_ticket' | 'reply'
    required this.userId,
    required this.message,
    this.ticketId,
    this.subject,
    this.category,
    this.priority,
    this.orderId,
    this.orderNumber,
    this.productId,
    this.productName,
    this.orderItemsSummary,
    this.vendorId,
    this.vendorName,
    this.userRole = 'customer',
    this.userName,
    this.userEmail,
    this.isFromAdmin = false,
    this.nextStatusIfAdmin,
    this.attachmentBase64,
    this.attachmentFileName,
    required this.createdAt,
    this.lastError,
    this.retryCount = 0,
  });

  final String localId;
  final String clientRequestId;
  final String kind;
  final String userId;
  final String message;
  final String? ticketId;
  final String? subject;
  final String? category;
  final String? priority;
  final String? orderId;
  final String? orderNumber;
  final String? productId;
  final String? productName;
  final String? orderItemsSummary;
  final String? vendorId;
  final String? vendorName;
  final String userRole;
  final String? userName;
  final String? userEmail;
  final bool isFromAdmin;
  final String? nextStatusIfAdmin;
  final String? attachmentBase64;
  final String? attachmentFileName;
  final DateTime createdAt;
  final String? lastError;
  final int retryCount;

  Map<String, dynamic> toJson() => {
        'local_id': localId,
        'client_request_id': clientRequestId,
        'kind': kind,
        'user_id': userId,
        'message': message,
        if (ticketId != null) 'ticket_id': ticketId,
        if (subject != null) 'subject': subject,
        if (category != null) 'category': category,
        if (priority != null) 'priority': priority,
        if (orderId != null) 'order_id': orderId,
        if (orderNumber != null) 'order_number': orderNumber,
        if (productId != null) 'product_id': productId,
        if (productName != null) 'product_name': productName,
        if (orderItemsSummary != null) 'order_items_summary': orderItemsSummary,
        if (vendorId != null) 'vendor_id': vendorId,
        if (vendorName != null) 'vendor_name': vendorName,
        'user_role': userRole,
        if (userName != null) 'user_name': userName,
        if (userEmail != null) 'user_email': userEmail,
        'is_from_admin': isFromAdmin,
        if (nextStatusIfAdmin != null) 'next_status_if_admin': nextStatusIfAdmin,
        if (attachmentBase64 != null) 'attachment_base64': attachmentBase64,
        if (attachmentFileName != null)
          'attachment_file_name': attachmentFileName,
        'created_at': createdAt.toIso8601String(),
        if (lastError != null) 'last_error': lastError,
        'retry_count': retryCount,
      };

  factory SupportOutboxItem.fromJson(Map<String, dynamic> json) {
    return SupportOutboxItem(
      localId: json['local_id']?.toString() ?? '',
      clientRequestId: json['client_request_id']?.toString() ?? '',
      kind: json['kind']?.toString() ?? 'create_ticket',
      userId: json['user_id']?.toString() ?? '',
      message: json['message']?.toString() ?? '',
      ticketId: json['ticket_id']?.toString(),
      subject: json['subject']?.toString(),
      category: json['category']?.toString(),
      priority: json['priority']?.toString(),
      orderId: json['order_id']?.toString(),
      orderNumber: json['order_number']?.toString(),
      productId: json['product_id']?.toString(),
      productName: json['product_name']?.toString(),
      orderItemsSummary: json['order_items_summary']?.toString(),
      vendorId: json['vendor_id']?.toString(),
      vendorName: json['vendor_name']?.toString(),
      userRole: json['user_role']?.toString() ?? 'customer',
      userName: json['user_name']?.toString(),
      userEmail: json['user_email']?.toString(),
      isFromAdmin: json['is_from_admin'] == true,
      nextStatusIfAdmin: json['next_status_if_admin']?.toString(),
      attachmentBase64: json['attachment_base64']?.toString(),
      attachmentFileName: json['attachment_file_name']?.toString(),
      createdAt: DateTime.tryParse(json['created_at']?.toString() ?? '') ??
          DateTime.now(),
      lastError: json['last_error']?.toString(),
      retryCount: (json['retry_count'] as num?)?.toInt() ?? 0,
    );
  }

  SupportOutboxItem copyWith({
    String? lastError,
    int? retryCount,
  }) =>
      SupportOutboxItem(
        localId: localId,
        clientRequestId: clientRequestId,
        kind: kind,
        userId: userId,
        message: message,
        ticketId: ticketId,
        subject: subject,
        category: category,
        priority: priority,
        orderId: orderId,
        orderNumber: orderNumber,
        productId: productId,
        productName: productName,
        orderItemsSummary: orderItemsSummary,
        vendorId: vendorId,
        vendorName: vendorName,
        userRole: userRole,
        userName: userName,
        userEmail: userEmail,
        isFromAdmin: isFromAdmin,
        nextStatusIfAdmin: nextStatusIfAdmin,
        attachmentBase64: attachmentBase64,
        attachmentFileName: attachmentFileName,
        createdAt: createdAt,
        lastError: lastError ?? this.lastError,
        retryCount: retryCount ?? this.retryCount,
      );

  @override
  List<Object?> get props => [localId, clientRequestId, kind, retryCount, lastError];
}

class SupportAnalyticsSnapshot extends Equatable {
  const SupportAnalyticsSnapshot({
    required this.total,
    required this.openCount,
    required this.inProgressCount,
    required this.resolvedCount,
    required this.criticalCount,
    required this.highCount,
    required this.overdueCount,
    required this.unassignedCount,
    required this.unreadForAdminCount,
    required this.customerCount,
    required this.vendorCount,
    required this.avgFirstResponse,
    required this.avgResolution,
    required this.categoryBreakdown,
    required this.priorityBreakdown,
  });

  final int total;
  final int openCount;
  final int inProgressCount;
  final int resolvedCount;
  final int criticalCount;
  final int highCount;
  final int overdueCount;
  final int unassignedCount;
  final int unreadForAdminCount;
  final int customerCount;
  final int vendorCount;
  final Duration? avgFirstResponse;
  final Duration? avgResolution;
  final Map<SupportCategory, int> categoryBreakdown;
  final Map<TicketPriority, int> priorityBreakdown;

  @override
  List<Object?> get props => [
        total,
        openCount,
        inProgressCount,
        resolvedCount,
        criticalCount,
        highCount,
        overdueCount,
        unassignedCount,
        unreadForAdminCount,
        customerCount,
        vendorCount,
        avgFirstResponse,
        avgResolution,
      ];
}

SupportAnalyticsSnapshot computeSupportAnalytics(
  List<SupportTicket> tickets, {
  DateTime? now,
}) {
  final clock = now ?? DateTime.now();
  int open = 0;
  int inProgress = 0;
  int resolved = 0;
  int critical = 0;
  int high = 0;
  int overdue = 0;
  int unassigned = 0;
  int unread = 0;
  int customers = 0;
  int vendors = 0;

  int firstRespSumMs = 0;
  int firstRespCount = 0;
  int resSumMs = 0;
  int resCount = 0;

  final catCounts = <SupportCategory, int>{
    for (final c in SupportCategory.values) c: 0,
  };
  final prioCounts = <TicketPriority, int>{
    for (final p in TicketPriority.values) p: 0,
  };

  for (final t in tickets) {
    if (t.status == TicketStatus.open) {
      open++;
    } else if (t.status == TicketStatus.inProgress) {
      inProgress++;
    } else {
      resolved++;
    }

    if (t.priority == TicketPriority.critical) critical++;
    if (t.priority == TicketPriority.high) high++;
    if (t.isOverdueAt(clock)) overdue++;
    if ((t.assignedAdminId ?? '').trim().isEmpty && !t.isResolved) {
      unassigned++;
    }
    if (t.unreadByAdmin > 0) unread++;
    if (t.userRole == 'vendor') {
      vendors++;
    } else {
      customers++;
    }

    catCounts[t.category] = (catCounts[t.category] ?? 0) + 1;
    prioCounts[t.priority] = (prioCounts[t.priority] ?? 0) + 1;

    final fr = t.firstResponseDuration;
    if (fr != null) {
      firstRespSumMs += fr.inMilliseconds;
      firstRespCount++;
    }
    final rd = t.resolutionDuration;
    if (rd != null) {
      resSumMs += rd.inMilliseconds;
      resCount++;
    }
  }

  return SupportAnalyticsSnapshot(
    total: tickets.length,
    openCount: open,
    inProgressCount: inProgress,
    resolvedCount: resolved,
    criticalCount: critical,
    highCount: high,
    overdueCount: overdue,
    unassignedCount: unassigned,
    unreadForAdminCount: unread,
    customerCount: customers,
    vendorCount: vendors,
    avgFirstResponse: firstRespCount > 0
        ? Duration(milliseconds: firstRespSumMs ~/ firstRespCount)
        : null,
    avgResolution: resCount > 0
        ? Duration(milliseconds: resSumMs ~/ resCount)
        : null,
    categoryBreakdown: catCounts,
    priorityBreakdown: prioCounts,
  );
}
