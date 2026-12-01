import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/route_names.dart';
import '../../../../core/extensions/build_context_ext.dart';
import '../../../../core/network/firebase_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_loading.dart';

final notificationsProvider =
    StreamProvider<List<Map<String, dynamic>>>((ref) {
  if (Firebase.apps.isEmpty) return Stream.value(const []);
  final auth = ref.watch(firebaseAuthProvider);
  final db = ref.watch(firebaseDatabaseProvider);
  final userId = auth.currentUser?.uid;
  if (userId == null) return Stream.value(const []);

  return db.ref('notifications/$userId').onValue.map((event) {
    final val = event.snapshot.value;
    if (val is! Map) return <Map<String, dynamic>>[];
    final items = val.entries
        .map((e) {
          final map = Map<String, dynamic>.from(e.value as Map);
          map['id'] ??= e.key;
          return map;
        })
        .toList();
    items.sort((a, b) =>
        (b['created_at'] as String? ?? '').compareTo(a['created_at'] as String? ?? ''));
    return items;
  });
});

final unreadNotificationsCountProvider = Provider<int>((ref) {
  final notifs = ref.watch(notificationsProvider).asData?.value ?? const [];
  return notifs.where((n) => n['is_read'] != true).length;
});

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  Future<void> _markAllRead(WidgetRef ref, List<Map<String, dynamic>> notifs) async {
    final uid = ref.read(firebaseAuthProvider).currentUser?.uid;
    if (uid == null) return;
    final db = ref.read(firebaseDatabaseProvider);
    for (final n in notifs) {
      if (n['is_read'] != true && n['id'] != null) {
        await db.ref('notifications/$uid/${n['id']}').update({'is_read': true});
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifsAsync = ref.watch(notificationsProvider);

    return Scaffold(
      backgroundColor: context.scaffoldBg,
      appBar: AppBar(
        title: Text(context.tr('الإشعارات', 'Notifications')),
        actions: [
          notifsAsync.maybeWhen(
            data: (items) => items.any((n) => n['is_read'] != true)
                ? TextButton(
                    onPressed: () => _markAllRead(ref, items),
                    child: Text(
                      context.tr('قراءة الكل', 'Mark all read'),
                      style: const TextStyle(color: AppColors.primary),
                    ),
                  )
                : const SizedBox.shrink(),
            orElse: () => const SizedBox.shrink(),
          ),
        ],
      ),
      body: notifsAsync.when(
        data: (notifs) {
          if (notifs.isEmpty) {
            return AppEmptyWidget(
              message: context.tr('لا توجد إشعارات حالياً', 'No notifications yet'),
              icon: Icons.notifications_none_outlined,
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: notifs.length,
            itemBuilder: (_, i) {
              final n = notifs[i];
              final isRead = n['is_read'] as bool? ?? false;
              return InkWell(
                borderRadius: AppRadius.card,
                onTap: () async {
                  final uid = Firebase.apps.isNotEmpty
                      ? ref.read(firebaseAuthProvider).currentUser?.uid
                      : null;
                  if (uid != null && !isRead && n['id'] != null) {
                    await ref
                        .read(firebaseDatabaseProvider)
                        .ref('notifications/$uid/${n['id']}')
                        .update({'is_read': true});
                  }
                  if (!context.mounted) return;
                  final ticketId = n['ticket_id']?.toString() ?? '';
                  final orderId = n['order_id']?.toString() ?? '';
                  if (ticketId.isNotEmpty) {
                    context.push('/support/ticket/$ticketId');
                  } else if (n['type']?.toString().startsWith('support') == true) {
                    context.push(RouteNames.support);
                  } else if (orderId.isNotEmpty) {
                    context.push('/order-tracking/$orderId');
                  }
                },
                child: Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: isRead
                        ? context.cardBg
                        : AppColors.primary.withValues(alpha: 0.08),
                    borderRadius: AppRadius.card,
                    border: Border.all(
                      color: isRead
                          ? context.borderCol
                          : AppColors.primary.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.notifications_outlined,
                          color: AppColors.primary,
                          size: 18,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (n['title'] != null)
                              Text(
                                n['title'] as String,
                                style: AppTypography.titleSmall
                                    .copyWith(color: context.textPrimary),
                              ),
                            if (n['body'] != null)
                              Text(
                                n['body'] as String,
                                style: AppTypography.bodySmall.copyWith(
                                  color: context.textSecondary,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (!isRead)
                        Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            color: AppColors.primary,
                            shape: BoxShape.circle,
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          );
        },
        loading: () => const AppLoadingSpinner(),
        error: (e, _) => AppErrorWidget(
          message: context.tr('تعذر تحميل الإشعارات', 'Failed to load notifications'),
        ),
      ),
    );
  }
}
