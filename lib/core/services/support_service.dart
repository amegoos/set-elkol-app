import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/presentation/providers/auth_provider.dart';
import '../domain/entities/support_ticket.dart';
import '../network/firebase_providers.dart';

class SupportService {
  SupportService(this._db, [this._functions]);

  final FirebaseDatabase _db;
  final FirebaseFunctions? _functions;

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

  Future<List<SupportTicket>> getTickets(
      {String? userId, bool isAdmin = false}) async {
    try {
      final Query query = (!isAdmin && userId != null)
          ? _db.ref('support_tickets').orderByChild('user_id').equalTo(userId)
          : _db.ref('support_tickets');
      final snapshot = await query.get().timeout(const Duration(seconds: 6));
      if (!snapshot.exists || snapshot.value == null) return const [];
      return parseTicketsMap(
        snapshot.value,
        filterUserId: isAdmin ? null : userId,
      );
    } catch (e) {
      debugPrint('[SupportService] Error getting tickets: $e');
      return const [];
    }
  }

  Stream<List<SupportTicket>> watchUserTickets(String userId) {
    final controller = StreamController<List<SupportTicket>>();
    final sub = _db
        .ref('support_tickets')
        .orderByChild('user_id')
        .equalTo(userId)
        .onValue
        .listen(
      (event) {
        if (!controller.isClosed) {
          controller.add(
            parseTicketsMap(event.snapshot.value, filterUserId: userId),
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

  Stream<List<SupportTicket>> watchAllTickets() {
    final controller = StreamController<List<SupportTicket>>();
    final sub = _db.ref('support_tickets').onValue.listen(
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

  Stream<List<SupportMessage>> watchMessages(String ticketId) {
    final controller = StreamController<List<SupportMessage>>();
    final sub = _db.ref('support_messages/$ticketId').onValue.listen(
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
    TicketPriority priority = TicketPriority.medium,
  }) async {
    final cleanSubject = subject.trim();
    final cleanMessage = initialMessage.trim();
    final cleanOrderId =
        orderId != null && orderId.trim().isNotEmpty ? orderId.trim() : null;
    if (cleanSubject.isEmpty || cleanMessage.isEmpty) return null;

    // 1. Try trusted Cloud Function first
    if (_functions != null) {
      try {
        final res = await _functions
            .httpsCallable('createSupportTicket')
            .call({
              'subject': cleanSubject,
              'message': cleanMessage,
              'category': category.dbValue,
              'priority': priority.dbValue,
              if (cleanOrderId != null) 'order_id': cleanOrderId,
              if (userName != null) 'user_name': userName,
              if (userEmail != null) 'user_email': userEmail,
            })
            .timeout(const Duration(seconds: 8));
        final rawTicket = (res.data is Map) ? res.data['ticket'] : null;
        if (rawTicket is Map) {
          return SupportTicket.fromJson(Map<String, dynamic>.from(rawTicket));
        }
      } catch (e) {
        debugPrint('[SupportService] Callable createSupportTicket note: $e');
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
      final nowIso = DateTime.now().toIso8601String();
      final normalizedRole =
          userRole.toLowerCase() == 'vendor' ? 'vendor' : 'customer';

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
        'status': TicketStatus.open.dbValue,
        'priority': priority.dbValue,
        'last_message': cleanMessage,
        'last_sender_is_admin': false,
        'unread_by_admin': 1,
        'unread_by_user': 0,
        'created_at': nowIso,
        'updated_at': nowIso,
      };

      await ticketRef.set(ticketData);

      final msgRef = _db.ref('support_messages/$ticketId').push();
      await msgRef.set({
        'id': msgRef.key,
        'ticket_id': ticketId,
        'sender_id': userId,
        if (userName != null && userName.isNotEmpty) 'sender_name': userName,
        'sender_role': normalizedRole,
        'message': cleanMessage,
        'is_from_admin': false,
        'created_at': nowIso,
      });

      return SupportTicket.fromJson(ticketData);
    } catch (e) {
      debugPrint('[SupportService] Error creating ticket: $e');
      return null;
    }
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
          'resolved_at': nowIso,
      });
      return true;
    } catch (e) {
      debugPrint('[SupportService] Error updating ticket status: $e');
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
  }) async {
    final cleanMsg = message.trim();
    if (cleanMsg.isEmpty) return false;

    if (_functions != null) {
      try {
        await _functions.httpsCallable('replySupportTicket').call({
          'ticket_id': ticketId,
          'message': cleanMsg,
          if (isFromAdmin && nextStatusIfAdmin != null)
            'status': nextStatusIfAdmin.dbValue,
        }).timeout(const Duration(seconds: 8));
        return true;
      } catch (e) {
        debugPrint('[SupportService] Callable replySupportTicket note: $e');
      }
    }

    try {
      final ticketSnap = await _db.ref('support_tickets/$ticketId').get();
      if (!ticketSnap.exists || ticketSnap.value is! Map) return false;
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
        'created_at': nowIso,
      });

      final patch = <String, dynamic>{
        'updated_at': nowIso,
        'last_message': cleanMsg,
        'last_sender_is_admin': isFromAdmin,
      };
      if (isFromAdmin) {
        final currentUnreadUser =
            (ticketMap['unread_by_user'] as num?)?.toInt() ?? 0;
        patch['unread_by_admin'] = 0;
        patch['unread_by_user'] = currentUnreadUser + 1;
        patch['assigned_admin_id'] = senderId;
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
      }

      await _db.ref('support_tickets/$ticketId').update(patch);

      if (isFromAdmin) {
        final ownerId = ticketMap['user_id']?.toString() ?? '';
        if (ownerId.isNotEmpty) {
          final notifRef = _db.ref('notifications/$ownerId').push();
          await notifRef.set({
            'id': notifRef.key,
            'title':
                'رد جديد من الدعم الفني (${ticketMap['ticket_number'] ?? ticketId})',
            'body': cleanMsg.length > 90
                ? '${cleanMsg.substring(0, 90)}...'
                : cleanMsg,
            'type': 'support',
            'ticket_id': ticketId,
            'is_read': false,
            'created_at': nowIso,
          });
        }
      }

      return true;
    } catch (e) {
      debugPrint('[SupportService] Error sending message: $e');
      return false;
    }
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
}

final supportServiceProvider = Provider<SupportService>((ref) {
  final db = ref.watch(firebaseDatabaseProvider);
  final functions = ref.watch(firebaseFunctionsProvider);
  return SupportService(db, functions);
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
  return ref.watch(supportServiceProvider).watchUserTickets(userId);
});

final allSupportTicketsProvider =
    StreamProvider<List<SupportTicket>>((ref) {
  return ref.watch(supportServiceProvider).watchAllTickets();
});

final ticketDetailStreamProvider =
    StreamProvider.family<SupportTicket?, String>((ref, ticketId) {
  return ref.watch(supportServiceProvider).watchTicket(ticketId);
});

final ticketMessagesStreamProvider =
    StreamProvider.family<List<SupportMessage>, String>((ref, ticketId) {
  return ref.watch(supportServiceProvider).watchMessages(ticketId);
});
