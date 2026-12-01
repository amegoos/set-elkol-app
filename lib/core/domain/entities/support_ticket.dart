import 'package:equatable/equatable.dart';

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
  medium,
  high,
  urgent;

  static TicketPriority fromString(String val) {
    switch (val.toLowerCase()) {
      case 'low':
        return TicketPriority.low;
      case 'high':
        return TicketPriority.high;
      case 'urgent':
        return TicketPriority.urgent;
      default:
        return TicketPriority.medium;
    }
  }

  String get dbValue => name;

  String get arabicLabel {
    switch (this) {
      case TicketPriority.low:
        return 'منخفضة';
      case TicketPriority.medium:
        return 'متوسطة';
      case TicketPriority.high:
        return 'عالية';
      case TicketPriority.urgent:
        return 'عاجلة 🔥';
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
    this.status = TicketStatus.open,
    this.priority = TicketPriority.medium,
    this.assignedAdminId,
    required this.createdAt,
    required this.updatedAt,
    this.resolvedAt,
    this.lastMessage,
    this.lastSenderIsAdmin = false,
    this.unreadByAdmin = 0,
    this.unreadByUser = 0,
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
  final TicketStatus status;
  final TicketPriority priority;
  final String? assignedAdminId;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? resolvedAt;
  final String? lastMessage;
  final bool lastSenderIsAdmin;
  final int unreadByAdmin;
  final int unreadByUser;

  String get displayCode =>
      ticketNumber != null && ticketNumber!.isNotEmpty
          ? ticketNumber!
          : 'TKT-${id.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').padRight(6, '0').substring(0, 6).toUpperCase()}';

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
      status: TicketStatus.fromString(json['status']?.toString() ?? 'open'),
      priority: TicketPriority.fromString(
          json['priority']?.toString() ?? 'medium'),
      assignedAdminId: json['assigned_admin_id']?.toString(),
      createdAt: DateTime.tryParse(json['created_at']?.toString() ?? '') ??
          DateTime.now(),
      updatedAt: DateTime.tryParse(json['updated_at']?.toString() ?? '') ??
          DateTime.now(),
      resolvedAt: DateTime.tryParse(json['resolved_at']?.toString() ?? ''),
      lastMessage: json['last_message']?.toString(),
      lastSenderIsAdmin: json['last_sender_is_admin'] == true,
      unreadByAdmin: (json['unread_by_admin'] as num?)?.toInt() ?? 0,
      unreadByUser: (json['unread_by_user'] as num?)?.toInt() ?? 0,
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
      'status': status.dbValue,
      'priority': priority.dbValue,
      'assigned_admin_id': assignedAdminId,
      'last_message': lastMessage,
      'last_sender_is_admin': lastSenderIsAdmin,
      'unread_by_admin': unreadByAdmin,
      'unread_by_user': unreadByUser,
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
        status,
        priority,
        assignedAdminId,
        createdAt,
        updatedAt,
        resolvedAt,
        lastMessage,
        lastSenderIsAdmin,
        unreadByAdmin,
        unreadByUser,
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
    required this.createdAt,
  });

  final String id;
  final String ticketId;
  final String senderId;
  final String? senderName;
  final String senderRole;
  final String message;
  final bool isFromAdmin;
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
        createdAt,
      ];
}
