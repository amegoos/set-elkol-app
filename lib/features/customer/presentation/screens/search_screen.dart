import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/extensions/build_context_ext.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_loading.dart';
import '../../../../core/widgets/app_smart_image.dart';
import '../providers/customer_providers.dart';

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _ctrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _ctrl.text = ref.read(searchQueryProvider);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _applyQuery(String value) {
    _ctrl.text = value;
    ref.read(searchQueryProvider.notifier).state = value;
  }

  void _submitQuery(String value) {
    final q = value.trim();
    ref.read(searchQueryProvider.notifier).state = q;
    if (q.isNotEmpty) {
      ref.read(recentSearchesProvider.notifier).addQuery(q);
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = ref.watch(searchQueryProvider);
    final filter = ref.watch(searchFilterProvider);
    final resultsAsync = ref.watch(searchResultsProvider);
    final recent = ref.watch(recentSearchesProvider);
    final categories = ref.watch(categoriesProvider).asData?.value ?? const [];
    final isAr = context.isAr;

    final hasFilter = filter.categoryId != null ||
        filter.healthyOnly ||
        filter.spicyOnly ||
        filter.maxPrice != null;

    return Scaffold(
      backgroundColor: context.scaffoldBg,
      appBar: AppBar(
        title: Text(context.tr('البحث والاستكشاف', 'Search & Discover')),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
            child: TextField(
              controller: _ctrl,
              onChanged: (v) =>
                  ref.read(searchQueryProvider.notifier).state = v,
              onSubmitted: _submitQuery,
              style: TextStyle(color: context.textPrimary),
              decoration: InputDecoration(
                hintText: context.tr(
                  'ابحثي عن وجبة، قسم، أو اسم مطبخ...',
                  'Search meals, categories, or kitchen names...',
                ),
                hintStyle: TextStyle(color: context.textMuted, fontSize: 13),
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: query.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded),
                        onPressed: () {
                          _ctrl.clear();
                          ref.read(searchQueryProvider.notifier).state = '';
                        },
                      )
                    : null,
              ),
            ),
          ),

          // Filter & Sort chips row
          SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                FilterChip(
                  label: Text(context.tr('أكل صحي 🥗', 'Healthy')),
                  selected: filter.healthyOnly,
                  selectedColor: AppColors.accent.withValues(alpha: 0.18),
                  onSelected: (v) => ref.read(searchFilterProvider.notifier).state =
                      filter.copyWith(healthyOnly: v),
                ),
                const SizedBox(width: 8),
                FilterChip(
                  label: Text(context.tr('سبايسي 🌶️', 'Spicy')),
                  selected: filter.spicyOnly,
                  selectedColor: Colors.orange.withValues(alpha: 0.2),
                  onSelected: (v) => ref.read(searchFilterProvider.notifier).state =
                      filter.copyWith(spicyOnly: v),
                ),
                const SizedBox(width: 8),
                ActionChip(
                  avatar: const Icon(Icons.sort_rounded, size: 16),
                  label: Text(_sortLabel(context, filter.sort)),
                  onPressed: () => _cycleSort(filter),
                ),
                const SizedBox(width: 8),
                ...categories.take(8).map((c) {
                  final selected = filter.categoryId == c.id;
                  return Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChoiceChip(
                      label: Text(isAr
                          ? c.name
                          : (c.nameEn.isNotEmpty ? c.nameEn : c.name)),
                      selected: selected,
                      selectedColor: AppColors.primary.withValues(alpha: 0.16),
                      onSelected: (_) {
                        ref.read(searchFilterProvider.notifier).state = selected
                            ? filter.copyWith(clearCategory: true)
                            : filter.copyWith(categoryId: c.id);
                      },
                    ),
                  );
                }),
              ],
            ),
          ),

          Expanded(
            child: (query.trim().isEmpty && !hasFilter)
                ? _EmptyDiscoveryView(
                    recent: recent,
                    onPickRecent: (term) {
                      _applyQuery(term);
                      _submitQuery(term);
                    },
                    onClearRecent: () =>
                        ref.read(recentSearchesProvider.notifier).clear(),
                    onPickSuggestion: (term) {
                      _applyQuery(term);
                      _submitQuery(term);
                    },
                  )
                : resultsAsync.when(
                    loading: () => const AppLoadingSpinner(),
                    error: (e, _) => AppErrorWidget(
                      message: context.tr('تعذر البحث حالياً', 'Search failed'),
                    ),
                    data: (items) {
                      if (items.isEmpty) {
                        return AppEmptyWidget(
                          message: context.tr(
                            'لا توجد نتائج مطابقة للبحث والفلاتر المختارة',
                            'No matching dishes or kitchens found',
                          ),
                          icon: Icons.search_off_rounded,
                        );
                      }

                      return ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: items.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (_, idx) {
                          final product = items[idx];
                          return InkWell(
                            borderRadius: AppRadius.card,
                            onTap: () {
                              _submitQuery(query);
                              context.push(
                                '/home/vendor/${product.vendorId}/product/${product.id}',
                              );
                            },
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: context.cardBg,
                                borderRadius: AppRadius.card,
                                border: Border.all(color: context.borderCol),
                              ),
                              child: Row(
                                children: [
                                  ClipRRect(
                                    borderRadius: AppRadius.medium,
                                    child: AppSmartImage(
                                      imageUrl: product.imageUrl ?? '',
                                      width: 78,
                                      height: 78,
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          product.name,
                                          style: AppTypography.titleSmall
                                              .copyWith(
                                                  color: context.textPrimary),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          product.vendorName,
                                          style: AppTypography.bodySmall
                                              .copyWith(
                                                  color: context.textSecondary),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          '${product.effectivePrice.toStringAsFixed(0)} ${context.tr('ج.م', 'EGP')}',
                                          style: AppTypography.priceTag,
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    onPressed: product.inStock
                                        ? () {
                                            ref
                                                .read(cartProvider.notifier)
                                                .addItem(product);
                                            context.showSnack(context.tr(
                                              'تمت الإضافة للسلة',
                                              'Added to cart',
                                            ));
                                          }
                                        : null,
                                    icon: Icon(
                                      Icons.add_shopping_cart_rounded,
                                      color: product.inStock
                                          ? AppColors.primary
                                          : context.textMuted,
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
        ],
      ),
    );
  }

  void _cycleSort(SearchFilterState filter) {
    const order = SearchSortOption.values;
    final next = order[(order.indexOf(filter.sort) + 1) % order.length];
    ref.read(searchFilterProvider.notifier).state = filter.copyWith(sort: next);
  }

  String _sortLabel(BuildContext context, SearchSortOption s) {
    switch (s) {
      case SearchSortOption.relevance:
        return context.tr('الأنسب', 'Relevant');
      case SearchSortOption.priceLowToHigh:
        return context.tr('السعر: الأقل', 'Price: Low');
      case SearchSortOption.priceHighToLow:
        return context.tr('السعر: الأعلى', 'Price: High');
      case SearchSortOption.topRated:
        return context.tr('الأعلى تقييماً', 'Top Rated');
    }
  }
}

class _EmptyDiscoveryView extends StatelessWidget {
  const _EmptyDiscoveryView({
    required this.recent,
    required this.onPickRecent,
    required this.onClearRecent,
    required this.onPickSuggestion,
  });

  final List<String> recent;
  final ValueChanged<String> onPickRecent;
  final VoidCallback onClearRecent;
  final ValueChanged<String> onPickSuggestion;

  @override
  Widget build(BuildContext context) {
    final suggestions = context.isAr
        ? ['طاجن', 'محشي', 'ملوخية', 'أم أحمد', 'حمام', 'حلويات']
        : ['Tagine', 'Mahshi', 'Molokhia', 'Grill', 'Desserts'];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (recent.isNotEmpty) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                context.tr('عمليات البحث الأخيرة', 'Recent Searches'),
                style: AppTypography.titleSmall
                    .copyWith(color: context.textPrimary),
              ),
              TextButton(
                onPressed: onClearRecent,
                child: Text(context.tr('مسح', 'Clear')),
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: recent
                .map((r) => ActionChip(
                      avatar: const Icon(Icons.history_rounded, size: 16),
                      label: Text(r),
                      onPressed: () => onPickRecent(r),
                    ))
                .toList(),
          ),
          const SizedBox(height: 20),
        ],
        Text(
          context.tr('اقتراحات سريعة', 'Popular Searches'),
          style: AppTypography.titleSmall.copyWith(color: context.textPrimary),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: suggestions
              .map((s) => ActionChip(
                    avatar: const Icon(Icons.local_fire_department_rounded,
                        size: 16, color: AppColors.primary),
                    label: Text(s),
                    onPressed: () => onPickSuggestion(s),
                  ))
              .toList(),
        ),
      ],
    );
  }
}
