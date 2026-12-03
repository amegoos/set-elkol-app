import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../features/auth/presentation/providers/auth_provider.dart';
import '../domain/entities/order_model.dart';
import '../domain/entities/support_ticket.dart';
import '../network/firebase_providers.dart';

class SupportAttachmentResult {
  const SupportAttachmentResult({required this.url, required this.path});
  final String url;
  final String path;
}

class SupportActionResult {
  const SupportActionResult({
    required this.ok,
    this.queuedOffline = false,
    this.duplicate = false,
    this.ticket,
    this.errorMessage,
  });

  final bool ok;
  final bool queuedOffline;
  final bool duplicate;
  final SupportTicket? ticket;
  final String? errorMessage;
}

class AuthorizedAdminSummary {
  const AuthorizedAdminSummary({
    required this.uid,
    required this.name,
    required this.email,
  });
  final String uid;
  final String name;
  final String email;
}

class SupportService {
  SupportService(this._db, [this._functions, this._storage]);

  final FirebaseDatabase _db;
  final FirebaseFunctions? _functions;
  final FirebaseStorage? _storage;
  static const Uuid _uuid = Uuid();
  static const String outboxBoxName = 'support_outbox_box';

  static List<SupportTicket> parseTicketsMap(dynamic val, {String? filterUserId}) {
    if (val is! Map) return const [];
    final list = <SupportTicket>[];
    for (final e in val.entries) {
      if (e.value is! Map) continue;
      final map = Map<String, dynamic>.from(e.value as Map);
      map['id'] ??= e.key.toString();
      final ticket = SupportTicket.fromJson(map);
      if (filterUserId == null || ticket.userId == filterUserId) {
        list.add(ticket);
      }
    }
    list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  static Future<bool> hasNetworkConnection() async {
    try {
      final results = await Connectivity()
          .checkConnectivity()
          .timeout(const Duration(seconds: 2));
      return results.any((r) => r != ConnectivityResult.none);
    } catch (_) {
      return true;
    }
  }

  String newClientRequestId() => _uuid.v4().replaceAll('-', '');

  Box<String>? get _outboxBox =>
      Hive.isBoxOpen(outboxBoxName) ? Hive.box<String>(outboxBoxName) : null;

  List<SupportOutboxItem> readOutbox({String? filterUserId}) {
    final box = _outboxBox;
    if (box == null) return const [];
    final items = <SupportOutboxItem>[];
    for (final key in box.keys) {
      final raw = box.get(key);
      if (raw == null || raw.isEmpty) continue;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          final item = SupportOutboxItem.fromJson(decoded);
          if (filterUserId == null || item.userId == filterUserId) {
            items.add(item);
          }
        }
      } catch (_) {}
    }
    items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return items;
  }

  Future<void> saveOutboxItem(SupportOutboxItem item) async {
    final box = _outboxBox;
    if (box == null) return;
    await box.put(item.localId, jsonEncode(item.toJson()));
  }

  Future<void> removeOutboxItem(String localId) async {
    final box = _outboxBox;
    if (box == null) return;
    await box.delete(localId);
  }

  /// Uploads an image attachment safely to `/support_attachments/$ownerUid/...`.
  Future<SupportAttachmentResult> uploadAttachment({
    required Uint8List bytes,
    required String fileName,
    required String ownerUid,
    void Function(double progress)? onProgress,
  }) async {
    if (_storage == null) {
      throw StateError('FirebaseStorage is not configured.');
    }
    if (bytes.isEmpty || bytes.lengthInBytes > 5 * 1024 * 1024) {
      throw ArgumentError('Attachment size must be between 1B and 5MB.');
    }

    final lower = fileName.toLowerCase();
    final contentType = lower.endsWith('.png')
        ? 'image/png'
        : lower.endsWith('.webp')
            ? 'image/webp'
            : 'image/jpeg';
    final cleanName = fileName
        .replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_')
        .replaceAll(RegExp(r'^_+'), '');
    final safeName =
        cleanName.isEmpty ? 'attachment.jpg' : cleanName;
    final path =
        'support_attachments/$ownerUid/${DateTime.now().millisecondsSinceEpoch}_$safeName';

    final ref = _storage.ref(path);
    final task = ref.putData(
      bytes,
      SettableMetadata(contentType: contentType),
    );

    StreamSubscription<TaskSnapshot>? sub;
    if (onProgress != null) {
      sub = task.snapshotEvents.listen((snap) {
        if (snap.totalBytes > 0) {
          onProgress(snap.bytesTransferred / snap.totalBytes);
        }
      });
    }
    try {
      await task.timeout(const Duration(seconds: 25));
      final url = await ref.getDownloadURL().timeout(const Duration(seconds: 10));
      return SupportAttachmentResult(url: url, path: path);
    } finally {
      await sub?.cancel();
    }
  }

  Future<List<SupportTicket>> getTickets(
      {String? userId, bool isAdmin = false, int limit = 40}) async {
    try {
      final Query query = (!isAdmin && userId != null)
          ? _db.ref('support_tickets').orderByChild('user_id').equalTo(userId)
          : _db
              .ref('support_tickets')
              .orderByChild('updated_at')
              .limitToLast(limit);
      final snapshot = await query.get().timeout(const Duration(seconds: 6));
      if (!snapshot.exists || snapshot.value == null) return const [];
      final parsed = parseTicketsMap(
        snapshot.value,
        filterUserId: isAdmin ? null : userId,
      );
      return parsed.length > limit ? parsed.sublist(0, limit) : parsed;
    } catch (e) {
      debugPrint('[SupportService] Error getting tickets: $e');
      return const [];
    }
  }

  /// Cursor pagination for older Admin tickets beyond initial page limit.
  Future<List<SupportTicket>> loadOlderAdminTickets({
    required String beforeUpdatedAt,
    int limit = 25,
  }) async {
    try {
      final snap = await _db
          .ref('support_tickets')
          .orderByChild('updated_at')
          .endBefore(beforeUpdatedAt)
          .limitToLast(limit)
          .get()
          .timeout(const Duration(seconds: 6));
      if (!snap.exists || snap.value == null) return const [];
      return parseTicketsMap(snap.value);
    } catch (e) {
      debugPrint('[SupportService] loadOlderAdminTickets error: $e');
      return const [];
    }
  }

  Stream<List<SupportTicket>> watchUserTickets(
    String userId, {
    int limit = 30,
  }) {
    final controller = StreamController<List<SupportTicket>>();
    final sub = _db
        .ref('support_tickets')
        .orderByChild('user_id')
        .equalTo(userId)
        .onValue
        .listen(
      (event) {
        if (!controller.isClosed) {
          final items =
              parseTicketsMap(event.snapshot.value, filterUserId: userId);
          controller.add(
            items.length > limit ? items.sublist(0, limit) : items,
          );
        }
      },
      onError: (Object e) {
        debugPrint('[SupportService] watchUserTickets error: $e');
        if (!controller.isClosed) controller.add(const []);
      },
    );
    controller.onCancel = () => sub.cancel();
    return controller.stream;
  }

  Stream<List<SupportTicket>> watchAllTickets({int limit = 40}) {
    final controller = StreamController<List<SupportTicket>>();
    final sub = _db
        .ref('support_tickets')
        .orderByChild('updated_at')
        .limitToLast(limit)
        .onValue
        .listen(
      (event) {
        if (!controller.isClosed) {
          controller.add(parseTicketsMap(event.snapshot.value));
        }
      },
      onError: (Object e) {
        debugPrint('[SupportService] watchAllTickets error: $e');
        if (!controller.isClosed) controller.add(const []);
      },
    );
    controller.onCancel = () => sub.cancel();
    return controller.stream;
  }

  Stream<SupportTicket?> watchTicket(String ticketId) {
    final controller = StreamController<SupportTicket?>();
    final sub = _db.ref('support_tickets/$ticketId').onValue.listen(
      (event) {
        if (controller.isClosed) return;
        final val = event.snapshot.value;
        if (val is Map) {
          final map = Map<String, dynamic>.from(val);
          map['id'] ??= ticketId;
          controller.add(SupportTicket.fromJson(map));
        } else {
          controller.add(null);
        }
      },
      onError: (Object e) {
        debugPrint('[SupportService] watchTicket error: $e');
        if (!controller.isClosed) controller.add(null);
      },
    );
    controller.onCancel = () => sub.cancel();
    return controller.stream;
  }

  Stream<List<SupportMessage>> watchMessages(String ticketId, {int limit = 80}) {
    final controller = StreamController<List<SupportMessage>>();
    final sub = _db
        .ref('support_messages/$ticketId')
        .orderByChild('created_at')
        .limitToLast(limit)
        .onValue
        .listen(
      (event) {
        if (controller.isClosed) return;
        final val = event.snapshot.value;
        if (val is! Map) {
          controller.add(const []);
          return;
        }
        final list = val.entries
            .where((e) => e.value is Map)
            .map((e) {
              final map = Map<String, dynamic>.from(e.value as Map);
              map['id'] ??= e.key.toString();
              return SupportMessage.fromJson(map);
            })
            .toList()
          ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
        controller.add(list);
      },
      onError: (Object e) {
        debugPrint('[SupportService] watchMessages error: $e');
        if (!controller.isClosed) controller.add(const []);
      },
    );
    controller.onCancel = () => sub.cancel();
    return controller.stream;
  }

  Future<SupportTicket?> createTicket({
    required String userId,
    required String subject,
    required String initialMessage,
    String userRole = 'customer',
    String? userName,
    String? userEmail,
    SupportCategory category = SupportCategory.general,
    String? orderId,
    String? orderNumber,
    String? productId,
    String? productName,
    String? orderItemsSummary,
    String? vendorId,
    String? vendorName,
    TicketPriority priority = TicketPriority.normal,
    String? attachmentUrl,
    String? attachmentPath,
    String? clientRequestId,
  }) async {
    final res = await createTicketWithResult(
      userId: userId,
      subject: subject,
      initialMessage: initialMessage,
      userRole: userRole,
      userName: userName,
      userEmail: userEmail,
      category: category,
      orderId: orderId,
      orderNumber: orderNumber,
      productId: productId,
      productName: productName,
      orderItemsSummary: orderItemsSummary,
      vendorId: vendorId,
      vendorName: vendorName,
      priority: priority,
      attachmentUrl: attachmentUrl,
      attachmentPath: attachmentPath,
      clientRequestId: clientRequestId,
      queueIfOffline: false,
    );
    return res.ticket;
  }

  /// Resolves real product, order number, and vendor details from RTDB when only [orderId] is known.
  Future<({
    String? orderNumber,
    String? productId,
    String? productName,
    String? orderItemsSummary,
    String? vendorId,
    String? vendorName,
  })> _resolveOrderMeta({
    required String orderId,
    String? orderNumber,
    String? productId,
    String? productName,
    String? orderItemsSummary,
    String? vendorId,
    String? vendorName,
  }) async {
    var resolvedOrderNumber = orderNumber?.trim();
    var resolvedProductId = productId?.trim();
    var resolvedProductName = productName?.trim();
    var resolvedItemsSummary = orderItemsSummary?.trim();
    var resolvedVendorId = vendorId?.trim();
    var resolvedVendorName = vendorName?.trim();

    if ((resolvedOrderNumber != null && resolvedOrderNumber.isNotEmpty) &&
        (resolvedProductName != null && resolvedProductName.isNotEmpty) &&
        (resolvedVendorName != null && resolvedVendorName.isNotEmpty)) {
      return (
        orderNumber: resolvedOrderNumber,
        productId: resolvedProductId,
        productName: resolvedProductName,
        orderItemsSummary: resolvedItemsSummary,
        vendorId: resolvedVendorId,
        vendorName: resolvedVendorName,
      );
    }

    try {
      final snap = await _db
          .ref('orders/$orderId')
          .get()
          .timeout(const Duration(seconds: 4));
      if (snap.exists && snap.value is Map) {
        final raw = Map<String, dynamic>.from(snap.value as Map);
        raw['id'] ??= orderId;
        final order = OrderModel.fromJson(raw);
        if (resolvedOrderNumber == null || resolvedOrderNumber.isEmpty) {
          resolvedOrderNumber = order.orderNumber?.trim();
        }
        if (resolvedVendorId == null || resolvedVendorId.isEmpty) {
          resolvedVendorId = order.vendorId?.trim();
        }
        if (resolvedVendorName == null || resolvedVendorName.isEmpty) {
          resolvedVendorName = order.vendorName?.trim();
        }
        if (resolvedItemsSummary == null || resolvedItemsSummary.isEmpty) {
          resolvedItemsSummary = SupportTicket.formatOrderItemsLabel(order);
        }
        if (resolvedProductName == null ||
            resolvedProductName.isEmpty ||
            SupportTicket.isGenericMealLabel(resolvedProductName)) {
          final items = SupportTicket.extractOrderItems(order);
          if (resolvedProductId != null && resolvedProductId.isNotEmpty) {
            final match =
                items.where((it) => it.productId == resolvedProductId).firstOrNull;
            if (match != null) resolvedProductName = match.productName;
          }
          resolvedProductName ??= resolvedItemsSummary;
          if ((resolvedProductId == null || resolvedProductId.isEmpty) &&
              items.length == 1) {
            resolvedProductId = items.first.productId;
          }
        }
      }
      if ((resolvedVendorName == null || resolvedVendorName.isEmpty) &&
          resolvedVendorId != null &&
          resolvedVendorId.isNotEmpty) {
        final vSnap = await _db
            .ref('vendors/$resolvedVendorId')
            .get()
            .timeout(const Duration(seconds: 3));
        if (vSnap.exists && vSnap.value is Map) {
          final vm = Map<String, dynamic>.from(vSnap.value as Map);
          resolvedVendorName =
              (vm['shop_name'] ?? vm['business_name'] ?? '').toString().trim();
        }
      }
    } catch (_) {}

    return (
      orderNumber: (resolvedOrderNumber != null && resolvedOrderNumber.isNotEmpty)
          ? resolvedOrderNumber
          : null,
      productId: (resolvedProductId != null && resolvedProductId.isNotEmpty)
          ? resolvedProductId
          : null,
      productName: (resolvedProductName != null &&
              resolvedProductName.isNotEmpty &&
              !SupportTicket.isGenericMealLabel(resolvedProductName))
          ? resolvedProductName
          : null,
      orderItemsSummary:
          (resolvedItemsSummary != null && resolvedItemsSummary.isNotEmpty)
              ? resolvedItemsSummary
              : null,
      vendorId: (resolvedVendorId != null && resolvedVendorId.isNotEmpty)
          ? resolvedVendorId
          : null,
      vendorName: (resolvedVendorName != null && resolvedVendorName.isNotEmpty)
          ? resolvedVendorName
          : null,
    );
  }

  Future<SupportActionResult> createTicketWithResult({
    required String userId,
    required String subject,
    required String initialMessage,
    String userRole = 'customer',
    String? userName,
    String? userEmail,
    SupportCategory category = SupportCategory.general,
    String? orderId,
    String? orderNumber,
    String? productId,
    String? productName,
    String? orderItemsSummary,
    String? vendorId,
    String? vendorName,
    TicketPriority priority = TicketPriority.normal,
    String? attachmentUrl,
    String? attachmentPath,
    Uint8List? pendingAttachmentBytes,
    String? pendingAttachmentFileName,
    String? clientRequestId,
    bool queueIfOffline = true,
  }) async {
    final cleanSubject = subject.trim();
    final cleanMessage = initialMessage.trim();
    final cleanOrderId =
        orderId != null && orderId.trim().isNotEmpty ? orderId.trim() : null;
    if (cleanSubject.isEmpty || cleanMessage.isEmpty) {
      return const SupportActionResult(
        ok: false,
        errorMessage: 'Subject and message are required.',
      );
    }

    var resolvedOrderNumber = orderNumber?.trim();
    var resolvedProductId = productId?.trim();
    var resolvedProductName =
        SupportTicket.isGenericMealLabel(productName) ? null : productName?.trim();
    var resolvedItemsSummary = orderItemsSummary?.trim();
    var resolvedVendorId = vendorId?.trim();
    var resolvedVendorName = vendorName?.trim();

    final reqId = clientRequestId ?? newClientRequestId();
    final online = await hasNetworkConnection();
    if (!online && queueIfOffline) {
      await _queueOfflineTicket(
        reqId: reqId,
        userId: userId,
        subject: cleanSubject,
        message: cleanMessage,
        category: category,
        priority: priority,
        orderId: cleanOrderId,
        orderNumber: resolvedOrderNumber,
        productId: resolvedProductId,
        productName: resolvedProductName,
        orderItemsSummary: resolvedItemsSummary,
        vendorId: resolvedVendorId,
        vendorName: resolvedVendorName,
        userRole: userRole,
        userName: userName,
        userEmail: userEmail,
        bytes: pendingAttachmentBytes,
        fileName: pendingAttachmentFileName,
        error: 'Offline',
      );
      return const SupportActionResult(ok: false, queuedOffline: true);
    }

    if (cleanOrderId != null) {
      final meta = await _resolveOrderMeta(
        orderId: cleanOrderId,
        orderNumber: resolvedOrderNumber,
        productId: resolvedProductId,
        productName: resolvedProductName,
        orderItemsSummary: resolvedItemsSummary,
        vendorId: resolvedVendorId,
        vendorName: resolvedVendorName,
      );
      resolvedOrderNumber = meta.orderNumber ?? resolvedOrderNumber;
      resolvedProductId = meta.productId ?? resolvedProductId;
      resolvedProductName = meta.productName ?? resolvedProductName;
      resolvedItemsSummary = meta.orderItemsSummary ?? resolvedItemsSummary;
      resolvedVendorId = meta.vendorId ?? resolvedVendorId;
      resolvedVendorName = meta.vendorName ?? resolvedVendorName;
    }

    String? resolvedUrl = attachmentUrl;
    String? resolvedPath = attachmentPath;
    if (resolvedUrl == null &&
        pendingAttachmentBytes != null &&
        pendingAttachmentFileName != null) {
      try {
        final uploaded = await uploadAttachment(
          bytes: pendingAttachmentBytes,
          fileName: pendingAttachmentFileName,
          ownerUid: userId,
        );
        resolvedUrl = uploaded.url;
        resolvedPath = uploaded.path;
      } catch (e) {
        if (queueIfOffline) {
          await _queueOfflineTicket(
            reqId: reqId,
            userId: userId,
            subject: cleanSubject,
            message: cleanMessage,
            category: category,
            priority: priority,
            orderId: cleanOrderId,
            orderNumber: resolvedOrderNumber,
            productId: resolvedProductId,
            productName: resolvedProductName,
            orderItemsSummary: resolvedItemsSummary,
            vendorId: resolvedVendorId,
            vendorName: resolvedVendorName,
            userRole: userRole,
            userName: userName,
            userEmail: userEmail,
            bytes: pendingAttachmentBytes,
            fileName: pendingAttachmentFileName,
            error: e.toString(),
          );
          return SupportActionResult(
            ok: false,
            queuedOffline: true,
            errorMessage: e.toString(),
          );
        }
        return SupportActionResult(ok: false, errorMessage: e.toString());
      }
    }

    // 1. Try trusted Cloud Function first (atomic idempotency + SLA + Admin notifications)
    if (_functions != null) {
      try {
        final res = await _functions
            .httpsCallable('createSupportTicket')
            .call({
              'subject': cleanSubject,
              'message': cleanMessage,
              'category': category.dbValue,
              'priority': priority.dbValue,
              'client_request_id': reqId,
              if (cleanOrderId != null) 'order_id': cleanOrderId,
              if (resolvedProductId != null) 'product_id': resolvedProductId,
              if (resolvedProductName != null)
                'product_name': resolvedProductName,
              if (userName != null) 'user_name': userName,
              if (userEmail != null) 'user_email': userEmail,
              if (resolvedUrl != null) 'attachment_url': resolvedUrl,
              if (resolvedPath != null) 'attachment_path': resolvedPath,
            })
            .timeout(const Duration(seconds: 9));
        final rawTicket = (res.data is Map) ? res.data['ticket'] : null;
        if (rawTicket is Map) {
          return SupportActionResult(
            ok: true,
            duplicate: res.data['duplicate'] == true,
            ticket: SupportTicket.fromJson(Map<String, dynamic>.from(rawTicket)),
          );
        }
      } catch (e) {
        debugPrint('[SupportService] Callable createSupportTicket note: $e');
        if (e is FirebaseFunctionsException &&
            (e.code == 'permission-denied' ||
                e.code == 'invalid-argument')) {
          return SupportActionResult(ok: false, errorMessage: e.message);
        }
      }
    }

    // 2. Direct Firebase RTDB fallback (strictly rule-enforced by database.rules.json)
    try {
      final ticketRef = _db.ref('support_tickets').push();
      final ticketId =
          ticketRef.key ?? 'ticket_${DateTime.now().millisecondsSinceEpoch}';
      final suffix = ticketId
          .replaceAll(RegExp(r'[^a-zA-Z0-9]'), '')
          .padRight(6, '0');
      final ticketNumber =
          'TKT-${suffix.substring(suffix.length - 6).toUpperCase()}';
      final now = DateTime.now();
      final nowIso = now.toIso8601String();
      final normalizedRole =
          userRole.toLowerCase() == 'vendor' ? 'vendor' : 'customer';
      final firstDue =
          now.add(SupportTicket.defaultFirstResponseSla(priority)).toIso8601String();
      final resDue =
          now.add(SupportTicket.defaultResolutionSla(priority)).toIso8601String();

      final ticketData = <String, dynamic>{
        'id': ticketId,
        'ticket_number': ticketNumber,
        'user_id': userId,
        'user_role': normalizedRole,
        if (userName != null && userName.isNotEmpty) 'user_name': userName,
        if (userEmail != null && userEmail.isNotEmpty) 'user_email': userEmail,
        'category': category.dbValue,
        'subject': cleanSubject,
        if (cleanOrderId != null) 'order_id': cleanOrderId,
        if (resolvedOrderNumber != null) 'order_number': resolvedOrderNumber,
        if (resolvedProductId != null) 'product_id': resolvedProductId,
        if (resolvedProductName != null) 'product_name': resolvedProductName,
        if (resolvedItemsSummary != null)
          'order_items_summary': resolvedItemsSummary,
        if (resolvedVendorId != null) 'vendor_id': resolvedVendorId,
        if (resolvedVendorName != null) 'vendor_name': resolvedVendorName,
        'status': TicketStatus.open.dbValue,
        'priority': priority.dbValue,
        'last_message': cleanMessage,
        'last_sender_is_admin': false,
        'unread_by_admin': 1,
        'unread_by_user': 0,
        'attachment_count': resolvedUrl != null ? 1 : 0,
        if (resolvedUrl != null) 'last_attachment_url': resolvedUrl,
        'first_response_due_at': firstDue,
        'resolution_due_at': resDue,
        'sla_due_at': firstDue,
        'client_request_id': reqId,
        'created_at': nowIso,
        'updated_at': nowIso,
      };

      await ticketRef.set(ticketData).timeout(const Duration(seconds: 7));

      final msgRef = _db.ref('support_messages/$ticketId').push();
      await msgRef.set({
        'id': msgRef.key,
        'ticket_id': ticketId,
        'sender_id': userId,
        if (userName != null && userName.isNotEmpty) 'sender_name': userName,
        'sender_role': normalizedRole,
        'message': cleanMessage,
        'is_from_admin': false,
        if (cleanOrderId != null) 'order_id': cleanOrderId,
        if (resolvedOrderNumber != null) 'order_number': resolvedOrderNumber,
        if (resolvedProductName != null) 'product_name': resolvedProductName,
        if (resolvedVendorName != null) 'vendor_name': resolvedVendorName,
        if (resolvedUrl != null) 'attachment_url': resolvedUrl,
        if (resolvedPath != null) 'attachment_path': resolvedPath,
        'client_request_id': reqId,
        'created_at': nowIso,
      }).timeout(const Duration(seconds: 7));

      return SupportActionResult(
        ok: true,
        ticket: SupportTicket.fromJson(ticketData),
      );
    } catch (e) {
      debugPrint('[SupportService] Error creating ticket: $e');
      if (queueIfOffline) {
        await _queueOfflineTicket(
          reqId: reqId,
          userId: userId,
          subject: cleanSubject,
          message: cleanMessage,
          category: category,
          priority: priority,
          orderId: cleanOrderId,
          orderNumber: resolvedOrderNumber,
          productId: resolvedProductId,
          productName: resolvedProductName,
          orderItemsSummary: resolvedItemsSummary,
          vendorId: resolvedVendorId,
          vendorName: resolvedVendorName,
          userRole: userRole,
          userName: userName,
          userEmail: userEmail,
          bytes: pendingAttachmentBytes,
          fileName: pendingAttachmentFileName,
          error: e.toString(),
        );
        return SupportActionResult(
          ok: false,
          queuedOffline: true,
          errorMessage: e.toString(),
        );
      }
      return SupportActionResult(ok: false, errorMessage: e.toString());
    }
  }

  Future<void> _queueOfflineTicket({
    required String reqId,
    required String userId,
    required String subject,
    required String message,
    required SupportCategory category,
    required TicketPriority priority,
    required String? orderId,
    String? orderNumber,
    String? productId,
    String? productName,
    String? orderItemsSummary,
    String? vendorId,
    String? vendorName,
    required String userRole,
    required String? userName,
    required String? userEmail,
    Uint8List? bytes,
    String? fileName,
    String? error,
  }) async {
    final canInlineAttach =
        bytes != null && bytes.lengthInBytes <= 1500 * 1024;
    await saveOutboxItem(
      SupportOutboxItem(
        localId: reqId,
        clientRequestId: reqId,
        kind: 'create_ticket',
        userId: userId,
        subject: subject,
        message: message,
        category: category.dbValue,
        priority: priority.dbValue,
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
        attachmentBase64: canInlineAttach ? base64Encode(bytes) : null,
        attachmentFileName: canInlineAttach ? fileName : null,
        createdAt: DateTime.now(),
        lastError: error,
      ),
    );
  }

  Future<bool> updateTicketStatus(String ticketId, TicketStatus status) async {
    if (_functions != null) {
      try {
        await _functions.httpsCallable('updateSupportTicketStatus').call({
          'ticket_id': ticketId,
          'status': status.dbValue,
        }).timeout(const Duration(seconds: 8));
        return true;
      } catch (e) {
        debugPrint(
            '[SupportService] Callable updateSupportTicketStatus note: $e');
      }
    }

    try {
      final nowIso = DateTime.now().toIso8601String();
      await _db.ref('support_tickets/$ticketId').update({
        'status': status.dbValue,
        'updated_at': nowIso,
        if (status == TicketStatus.resolved || status == TicketStatus.closed)
          'resolved_at': nowIso
        else
          'resolved_at': null,
      });
      return true;
    } catch (e) {
      debugPrint('[SupportService] Error updating ticket status: $e');
      return false;
    }
  }

  Future<bool> updateTicketPriority(
    String ticketId,
    TicketPriority priority,
  ) async {
    if (_functions != null) {
      try {
        await _functions.httpsCallable('updateSupportTicketPriority').call({
          'ticket_id': ticketId,
          'priority': priority.dbValue,
        }).timeout(const Duration(seconds: 8));
        return true;
      } catch (e) {
        debugPrint(
            '[SupportService] Callable updateSupportTicketPriority note: $e');
      }
    }

    try {
      await _db.ref('support_tickets/$ticketId').update({
        'priority': priority.dbValue,
        'updated_at': DateTime.now().toIso8601String(),
      });
      return true;
    } catch (e) {
      debugPrint('[SupportService] Error updating ticket priority: $e');
      return false;
    }
  }

  Future<bool> assignTicket({
    required String ticketId,
    required String assigneeUid,
  }) async {
    if (_functions != null) {
      try {
        await _functions.httpsCallable('assignSupportTicket').call({
          'ticket_id': ticketId,
          'assignee_uid': assigneeUid,
        }).timeout(const Duration(seconds: 8));
        return true;
      } catch (e) {
        debugPrint('[SupportService] Callable assignSupportTicket note: $e');
        if (e is FirebaseFunctionsException && e.code == 'permission-denied') {
          return false;
        }
      }
    }

    try {
      final adminCheck = await _db.ref('admins/$assigneeUid').get();
      if (!adminCheck.exists || adminCheck.value != true) return false;
      final profSnap = await _db.ref('profiles/$assigneeUid').get();
      final prof = profSnap.value is Map
          ? Map<String, dynamic>.from(profSnap.value as Map)
          : <String, dynamic>{};
      final nowIso = DateTime.now().toIso8601String();
      await _db.ref('support_tickets/$ticketId').update({
        'assigned_admin_id': assigneeUid,
        if (prof['full_name'] != null) 'assigned_admin_name': prof['full_name'],
        if (prof['email'] != null) 'assigned_admin_email': prof['email'],
        'assigned_at': nowIso,
        'updated_at': nowIso,
      });
      return true;
    } catch (e) {
      debugPrint('[SupportService] Error assigning ticket: $e');
      return false;
    }
  }

  Future<List<SupportMessage>> getMessages(String ticketId) async {
    try {
      final snapshot = await _db.ref('support_messages/$ticketId').get();
      if (snapshot.exists && snapshot.value is Map) {
        final data = snapshot.value as Map;
        final list = data.entries
            .where((e) => e.value is Map)
            .map((e) {
              final map = Map<String, dynamic>.from(e.value as Map);
              map['id'] ??= e.key.toString();
              return SupportMessage.fromJson(map);
            })
            .toList()
          ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
        return list;
      }
    } catch (e) {
      debugPrint('[SupportService] Error getting messages: $e');
    }
    return const [];
  }

  Future<bool> sendMessage({
    required String ticketId,
    required String senderId,
    required String message,
    String? senderName,
    String? senderRole,
    bool isFromAdmin = false,
    TicketStatus? nextStatusIfAdmin,
    String? attachmentUrl,
    String? attachmentPath,
    String? clientRequestId,
  }) async {
    final res = await sendMessageWithResult(
      ticketId: ticketId,
      senderId: senderId,
      message: message,
      senderName: senderName,
      senderRole: senderRole,
      isFromAdmin: isFromAdmin,
      nextStatusIfAdmin: nextStatusIfAdmin,
      attachmentUrl: attachmentUrl,
      attachmentPath: attachmentPath,
      clientRequestId: clientRequestId,
      queueIfOffline: false,
    );
    return res.ok;
  }

  Future<SupportActionResult> sendMessageWithResult({
    required String ticketId,
    required String senderId,
    required String message,
    String? senderName,
    String? senderRole,
    bool isFromAdmin = false,
    TicketStatus? nextStatusIfAdmin,
    String? attachmentUrl,
    String? attachmentPath,
    Uint8List? pendingAttachmentBytes,
    String? pendingAttachmentFileName,
    String? attachmentOwnerUid,
    String? clientRequestId,
    bool queueIfOffline = true,
  }) async {
    final cleanMsg = message.trim();
    if (cleanMsg.isEmpty) {
      return const SupportActionResult(ok: false, errorMessage: 'Empty message');
    }

    final reqId = clientRequestId ?? newClientRequestId();
    final online = await hasNetworkConnection();
    if (!online && queueIfOffline) {
      await _queueOfflineReply(
        reqId: reqId,
        ticketId: ticketId,
        userId: senderId,
        message: cleanMsg,
        userRole: senderRole ?? 'customer',
        userName: senderName,
        isFromAdmin: isFromAdmin,
        nextStatusIfAdmin: nextStatusIfAdmin,
        bytes: pendingAttachmentBytes,
        fileName: pendingAttachmentFileName,
        error: 'Offline',
      );
      return const SupportActionResult(ok: false, queuedOffline: true);
    }

    String? resolvedUrl = attachmentUrl;
    String? resolvedPath = attachmentPath;
    if (resolvedUrl == null &&
        pendingAttachmentBytes != null &&
        pendingAttachmentFileName != null) {
      try {
        final uploaded = await uploadAttachment(
          bytes: pendingAttachmentBytes,
          fileName: pendingAttachmentFileName,
          ownerUid: attachmentOwnerUid ?? senderId,
        );
        resolvedUrl = uploaded.url;
        resolvedPath = uploaded.path;
      } catch (e) {
        if (queueIfOffline) {
          await _queueOfflineReply(
            reqId: reqId,
            ticketId: ticketId,
            userId: senderId,
            message: cleanMsg,
            userRole: senderRole ?? 'customer',
            userName: senderName,
            isFromAdmin: isFromAdmin,
            nextStatusIfAdmin: nextStatusIfAdmin,
            bytes: pendingAttachmentBytes,
            fileName: pendingAttachmentFileName,
            error: e.toString(),
          );
          return SupportActionResult(
            ok: false,
            queuedOffline: true,
            errorMessage: e.toString(),
          );
        }
        return SupportActionResult(ok: false, errorMessage: e.toString());
      }
    }

    if (_functions != null) {
      try {
        final res = await _functions.httpsCallable('replySupportTicket').call({
          'ticket_id': ticketId,
          'message': cleanMsg,
          'client_request_id': reqId,
          if (isFromAdmin && nextStatusIfAdmin != null)
            'status': nextStatusIfAdmin.dbValue,
          if (resolvedUrl != null) 'attachment_url': resolvedUrl,
          if (resolvedPath != null) 'attachment_path': resolvedPath,
        }).timeout(const Duration(seconds: 9));
        return SupportActionResult(
          ok: true,
          duplicate: res.data is Map && res.data['duplicate'] == true,
        );
      } catch (e) {
        debugPrint('[SupportService] Callable replySupportTicket note: $e');
        if (e is FirebaseFunctionsException &&
            (e.code == 'permission-denied' || e.code == 'invalid-argument')) {
          return SupportActionResult(ok: false, errorMessage: e.message);
        }
      }
    }

    try {
      final ticketSnap = await _db
          .ref('support_tickets/$ticketId')
          .get()
          .timeout(const Duration(seconds: 6));
      if (!ticketSnap.exists || ticketSnap.value is! Map) {
        return const SupportActionResult(ok: false, errorMessage: 'Ticket not found');
      }
      final ticketMap = Map<String, dynamic>.from(ticketSnap.value as Map);

      final msgRef = _db.ref('support_messages/$ticketId').push();
      final nowIso = DateTime.now().toIso8601String();
      final resolvedSenderRole = isFromAdmin
          ? 'admin'
          : ((senderRole ?? 'customer').toLowerCase() == 'vendor'
              ? 'vendor'
              : 'customer');

      await msgRef.set({
        'id': msgRef.key,
        'ticket_id': ticketId,
        'sender_id': senderId,
        if (senderName != null && senderName.isNotEmpty)
          'sender_name': senderName,
        'sender_role': resolvedSenderRole,
        'message': cleanMsg,
        'is_from_admin': isFromAdmin,
        if (resolvedUrl != null) 'attachment_url': resolvedUrl,
        if (resolvedPath != null) 'attachment_path': resolvedPath,
        'client_request_id': reqId,
        'created_at': nowIso,
      }).timeout(const Duration(seconds: 6));

      final patch = <String, dynamic>{
        'updated_at': nowIso,
        'last_message': cleanMsg,
        'last_sender_is_admin': isFromAdmin,
      };
      if (resolvedUrl != null) {
        patch['attachment_count'] =
            ((ticketMap['attachment_count'] as num?)?.toInt() ?? 0) + 1;
        patch['last_attachment_url'] = resolvedUrl;
      }
      if (isFromAdmin) {
        final currentUnreadUser =
            (ticketMap['unread_by_user'] as num?)?.toInt() ?? 0;
        patch['unread_by_admin'] = 0;
        patch['unread_by_user'] = currentUnreadUser + 1;
        patch['last_admin_reply_at'] = nowIso;
        if (ticketMap['first_response_at'] == null) {
          patch['first_response_at'] = nowIso;
        }
        patch['assigned_admin_id'] ??= senderId;
        if (nextStatusIfAdmin != null) {
          patch['status'] = nextStatusIfAdmin.dbValue;
          if (nextStatusIfAdmin == TicketStatus.resolved) {
            patch['resolved_at'] = nowIso;
          }
        } else if (ticketMap['status'] == TicketStatus.open.dbValue) {
          patch['status'] = TicketStatus.inProgress.dbValue;
        }
      } else {
        final currentUnreadAdmin =
            (ticketMap['unread_by_admin'] as num?)?.toInt() ?? 0;
        patch['unread_by_admin'] = currentUnreadAdmin + 1;
        patch['unread_by_user'] = 0;
        patch['last_user_reply_at'] = nowIso;
      }

      await _db
          .ref('support_tickets/$ticketId')
          .update(patch)
          .timeout(const Duration(seconds: 6));

      return const SupportActionResult(ok: true);
    } catch (e) {
      debugPrint('[SupportService] Error sending message: $e');
      if (queueIfOffline) {
        await _queueOfflineReply(
          reqId: reqId,
          ticketId: ticketId,
          userId: senderId,
          message: cleanMsg,
          userRole: senderRole ?? 'customer',
          userName: senderName,
          isFromAdmin: isFromAdmin,
          nextStatusIfAdmin: nextStatusIfAdmin,
          bytes: pendingAttachmentBytes,
          fileName: pendingAttachmentFileName,
          error: e.toString(),
        );
        return SupportActionResult(
          ok: false,
          queuedOffline: true,
          errorMessage: e.toString(),
        );
      }
      return SupportActionResult(ok: false, errorMessage: e.toString());
    }
  }

  Future<void> _queueOfflineReply({
    required String reqId,
    required String ticketId,
    required String userId,
    required String message,
    required String userRole,
    required String? userName,
    required bool isFromAdmin,
    required TicketStatus? nextStatusIfAdmin,
    Uint8List? bytes,
    String? fileName,
    String? error,
  }) async {
    final canInlineAttach =
        bytes != null && bytes.lengthInBytes <= 1500 * 1024;
    await saveOutboxItem(
      SupportOutboxItem(
        localId: reqId,
        clientRequestId: reqId,
        kind: 'reply',
        ticketId: ticketId,
        userId: userId,
        message: message,
        userRole: userRole,
        userName: userName,
        isFromAdmin: isFromAdmin,
        nextStatusIfAdmin: nextStatusIfAdmin?.dbValue,
        attachmentBase64: canInlineAttach ? base64Encode(bytes) : null,
        attachmentFileName: canInlineAttach ? fileName : null,
        createdAt: DateTime.now(),
        lastError: error,
      ),
    );
  }

  Future<SupportActionResult> retryOutboxItem(SupportOutboxItem item) async {
    final Uint8List? bytes = item.attachmentBase64 != null
        ? base64Decode(item.attachmentBase64!)
        : null;

    if (item.kind == 'create_ticket') {
      final res = await createTicketWithResult(
        userId: item.userId,
        subject: item.subject ?? 'طلب مساعدة',
        initialMessage: item.message,
        userRole: item.userRole,
        userName: item.userName,
        userEmail: item.userEmail,
        category: SupportCategory.fromString(item.category),
        orderId: item.orderId,
        orderNumber: item.orderNumber,
        productId: item.productId,
        productName: item.productName,
        orderItemsSummary: item.orderItemsSummary,
        vendorId: item.vendorId,
        vendorName: item.vendorName,
        priority: TicketPriority.fromString(item.priority),
        pendingAttachmentBytes: bytes,
        pendingAttachmentFileName: item.attachmentFileName,
        clientRequestId: item.clientRequestId,
        queueIfOffline: false,
      );
      if (res.ok) {
        await removeOutboxItem(item.localId);
      } else {
        await saveOutboxItem(
          item.copyWith(
            retryCount: item.retryCount + 1,
            lastError: res.errorMessage ?? 'Retry failed',
          ),
        );
      }
      return res;
    }

    final res = await sendMessageWithResult(
      ticketId: item.ticketId ?? '',
      senderId: item.userId,
      message: item.message,
      senderName: item.userName,
      senderRole: item.userRole,
      isFromAdmin: item.isFromAdmin,
      nextStatusIfAdmin: item.nextStatusIfAdmin != null
          ? TicketStatus.fromString(item.nextStatusIfAdmin!)
          : null,
      pendingAttachmentBytes: bytes,
      pendingAttachmentFileName: item.attachmentFileName,
      clientRequestId: item.clientRequestId,
      queueIfOffline: false,
    );
    if (res.ok) {
      await removeOutboxItem(item.localId);
    } else {
      await saveOutboxItem(
        item.copyWith(
          retryCount: item.retryCount + 1,
          lastError: res.errorMessage ?? 'Retry failed',
        ),
      );
    }
    return res;
  }

  Future<void> markTicketRead({
    required String ticketId,
    required bool asAdmin,
  }) async {
    try {
      await _db.ref('support_tickets/$ticketId').update({
        if (asAdmin) 'unread_by_admin': 0 else 'unread_by_user': 0,
      });
    } catch (e) {
      debugPrint('[SupportService] Error marking ticket read: $e');
    }
  }

  Stream<List<Map<String, dynamic>>> watchAdminNotifications() {
    final controller = StreamController<List<Map<String, dynamic>>>();
    final sub = _db
        .ref('admin_notifications')
        .orderByChild('created_at')
        .limitToLast(60)
        .onValue
        .listen(
      (event) {
        if (controller.isClosed) return;
        final val = event.snapshot.value;
        if (val is! Map) {
          controller.add(const []);
          return;
        }
        final list = val.entries
            .where((e) => e.value is Map)
            .map((e) {
              final m = Map<String, dynamic>.from(e.value as Map);
              m['id'] ??= e.key.toString();
              return m;
            })
            .toList()
          ..sort((a, b) => (b['created_at']?.toString() ?? '')
              .compareTo(a['created_at']?.toString() ?? ''));
        controller.add(list);
      },
      onError: (Object e) {
        debugPrint('[SupportService] watchAdminNotifications error: $e');
        if (!controller.isClosed) controller.add(const []);
      },
    );
    controller.onCancel = () => sub.cancel();
    return controller.stream;
  }

  Future<void> markAdminNotificationRead(String notifId) async {
    try {
      await _db
          .ref('admin_notifications/$notifId')
          .update({'is_read': true});
    } catch (_) {}
  }

  Future<void> markAllAdminNotificationsRead(List<String> ids) async {
    for (final id in ids) {
      await markAdminNotificationRead(id);
    }
  }

  Stream<List<AdminAuditLog>> watchAdminAuditLogs({int limit = 80}) {
    final controller = StreamController<List<AdminAuditLog>>();
    final sub = _db
        .ref('admin_audit_logs')
        .orderByChild('timestamp')
        .limitToLast(limit)
        .onValue
        .listen(
      (event) {
        if (controller.isClosed) return;
        final val = event.snapshot.value;
        if (val is! Map) {
          controller.add(const []);
          return;
        }
        final list = val.entries
            .where((e) => e.value is Map)
            .map((e) {
              final m = Map<String, dynamic>.from(e.value as Map);
              m['id'] ??= e.key.toString();
              return AdminAuditLog.fromJson(m);
            })
            .toList()
          ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
        controller.add(list);
      },
      onError: (Object e) {
        debugPrint('[SupportService] watchAdminAuditLogs error: $e');
        if (!controller.isClosed) controller.add(const []);
      },
    );
    controller.onCancel = () => sub.cancel();
    return controller.stream;
  }

  Future<List<AuthorizedAdminSummary>> fetchAuthorizedAdmins() async {
    try {
      final adminsSnap = await _db.ref('admins').get();
      if (!adminsSnap.exists || adminsSnap.value is! Map) return const [];
      final adminsMap = Map<String, dynamic>.from(adminsSnap.value as Map);
      final list = <AuthorizedAdminSummary>[];
      for (final entry in adminsMap.entries) {
        if (entry.value != true) continue;
        final uid = entry.key;
        final profSnap = await _db.ref('profiles/$uid').get();
        final prof = profSnap.value is Map
            ? Map<String, dynamic>.from(profSnap.value as Map)
            : <String, dynamic>{};
        list.add(
          AuthorizedAdminSummary(
            uid: uid,
            name: prof['full_name']?.toString() ?? 'مشرف ست الكل',
            email: prof['email']?.toString() ?? 'setelkol.support@gmail.com',
          ),
        );
      }
      return list;
    } catch (e) {
      debugPrint('[SupportService] fetchAuthorizedAdmins error: $e');
      return const [];
    }
  }
}

final supportServiceProvider = Provider<SupportService>((ref) {
  final db = ref.watch(firebaseDatabaseProvider);
  final functions = ref.watch(firebaseFunctionsProvider);
  final storage =
      Firebase.apps.isNotEmpty ? ref.watch(firebaseStorageProvider) : null;
  return SupportService(db, functions, storage);
});

final myTicketsLimitProvider = StateProvider<int>((ref) => 25);
final adminTicketsLimitProvider = StateProvider<int>((ref) => 40);

final firebaseOnlineProvider = StreamProvider<bool>((ref) {
  if (Firebase.apps.isEmpty) return Stream.value(true);
  final db = ref.watch(firebaseDatabaseProvider);
  return db.ref('.info/connected').onValue.map((e) => e.snapshot.value == true);
});

final supportOutboxRefreshProvider = StateProvider<int>((ref) => 0);

final mySupportOutboxProvider = Provider<List<SupportOutboxItem>>((ref) {
  ref.watch(supportOutboxRefreshProvider);
  final profile = ref.watch(currentProfileProvider);
  final fbUid = Firebase.apps.isNotEmpty
      ? ref.watch(firebaseAuthProvider).currentUser?.uid
      : null;
  final uid = profile?.id ?? fbUid;
  if (!Hive.isBoxOpen(SupportService.outboxBoxName)) return const [];
  if (Firebase.apps.isEmpty) return const [];
  return ref.watch(supportServiceProvider).readOutbox(filterUserId: uid);
});

final mySupportTicketsProvider =
    StreamProvider<List<SupportTicket>>((ref) {
  final profile = ref.watch(currentProfileProvider);
  final fbUid = Firebase.apps.isNotEmpty
      ? ref.watch(firebaseAuthProvider).currentUser?.uid
      : null;
  final userId = profile?.id ?? fbUid;
  if (userId == null || userId.isEmpty || Firebase.apps.isEmpty) {
    return Stream.value(const []);
  }
  final limit = ref.watch(myTicketsLimitProvider);
  return ref
      .watch(supportServiceProvider)
      .watchUserTickets(userId, limit: limit);
});

final mySupportUnreadCountProvider = Provider<int>((ref) {
  final tickets =
      ref.watch(mySupportTicketsProvider).asData?.value ?? const [];
  return tickets.fold<int>(0, (sum, t) => sum + t.unreadByUser);
});

final allSupportTicketsProvider =
    StreamProvider<List<SupportTicket>>((ref) {
  final limit = ref.watch(adminTicketsLimitProvider);
  return ref.watch(supportServiceProvider).watchAllTickets(limit: limit);
});

final ticketDetailStreamProvider =
    StreamProvider.family<SupportTicket?, String>((ref, ticketId) {
  return ref.watch(supportServiceProvider).watchTicket(ticketId);
});

final ticketMessagesStreamProvider =
    StreamProvider.family<List<SupportMessage>, String>((ref, ticketId) {
  return ref.watch(supportServiceProvider).watchMessages(ticketId);
});
