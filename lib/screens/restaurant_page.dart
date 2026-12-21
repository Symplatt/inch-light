import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../constants/app_colors.dart';
import '../models/restaurant_records.dart';
import '../providers/app_provider.dart';
import '../utils/journal_sort.dart';
import '../widgets/app_dialog.dart';
import '../widgets/tool_edit_dialog.dart';

const _pagePadding = EdgeInsets.fromLTRB(16, 8, 16, 24);
const _titleStyle = TextStyle(
  fontSize: 16,
  fontWeight: FontWeight.w400,
  color: AppColors.textDark,
);
const _secondaryStyle = TextStyle(
  fontSize: 13,
  color: AppColors.textGrey,
  height: 1.5,
);

class RestaurantPage extends StatelessWidget {
  const RestaurantPage({super.key, required this.onBack});
  final VoidCallback onBack;

  Future<void> _editList(BuildContext context, [RestaurantList? list]) async {
    final provider = context.read<AppProvider>();
    await showDialog<void>(
      context: context,
      builder: (_) => _EditRecordDialog(
        title: list == null ? '新增名单' : '重命名名单',
        nameLabel: '名单名称',
        name: list?.name ?? '',
        save: (input) => provider.updateRestaurants((data) {
          if (data.lists.any(
            (item) => item.id != list?.id && item.name == input.name,
          )) {
            throw StateError('名单名称已存在');
          }
          if (list == null) {
            final item = RestaurantList(
              id: const Uuid().v4(),
              name: input.name,
            );
            return RestaurantData(
              lists: [...data.lists, item],
              selectedId: item.id,
            );
          }
          final current = data.lists.firstWhere((item) => item.id == list.id);
          return data.replace(
            RestaurantList(
              id: current.id,
              name: input.name,
              restaurants: current.restaurants,
            ),
          );
        }),
      ),
    );
  }

  Future<void> _deleteList(BuildContext context, RestaurantList list) async {
    if (!await _confirmDelete(context, '删除名单？', '删除“${list.name}”及其中的饭店和菜品。')) {
      return;
    }
    if (!context.mounted) return;
    await _trySave(context, (provider) {
      return provider.updateRestaurants((data) {
        final remaining = data.lists
            .where((item) => item.id != list.id)
            .toList();
        if (remaining.isEmpty) return data;
        return RestaurantData(
          lists: remaining,
          selectedId: data.selected.id == list.id
              ? remaining.first.id
              : data.selected.id,
        );
      });
    });
  }

  Future<void> _selectList(BuildContext context) async {
    final data = context.read<AppProvider>().restaurants;
    final lists = sortedByJournalName(data.lists, (list) => list.name);
    final result = await showDialog<({String? id, String action})>(
      context: context,
      builder: (dialog) => AppAlertDialog(
        constraints: appListDialogConstraints,
        titlePadding: const EdgeInsets.fromLTRB(24, 12, 16, 0),
        title: Row(
          children: [
            const Expanded(child: Text('切换名单')),
            IconButton(
              tooltip: '新增名单',
              onPressed: () => Navigator.pop(dialog, (id: null, action: 'add')),
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        contentPadding: const EdgeInsets.fromLTRB(24, 12, 16, 12),
        content: SizedBox(
          width: 320,
          child: ListView(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            children: [
              for (final list in lists)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  minTileHeight: 48,
                  minVerticalPadding: 0,
                  title: Text(list.name, style: const TextStyle(fontSize: 14)),
                  onTap: () =>
                      Navigator.pop(dialog, (id: list.id, action: 'select')),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (list.id == data.selected.id)
                        const Icon(Icons.check, size: 20),
                      PopupMenuButton<String>(
                        tooltip: '管理名单',
                        icon: const Icon(Icons.more_horiz, size: 20),
                        onSelected: (action) => Navigator.pop(dialog, (
                          id: list.id,
                          action: action,
                        )),
                        itemBuilder: (_) => [
                          const PopupMenuItem(
                            value: 'edit',
                            child: Text('重命名'),
                          ),
                          if (lists.length > 1)
                            const PopupMenuItem(
                              value: 'delete',
                              child: Text(
                                '删除名单',
                                style: TextStyle(color: AppColors.danger),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (result == null || !context.mounted) return;
    if (result.action == 'add') {
      await _editList(context);
      return;
    }
    final list = data.lists.firstWhere((item) => item.id == result.id);
    switch (result.action) {
      case 'edit':
        await _editList(context, list);
      case 'delete':
        await _deleteList(context, list);
      case 'select':
        await _trySave(
          context,
          (provider) => provider.updateRestaurants((data) {
            if (!data.lists.any((item) => item.id == list.id)) return data;
            return RestaurantData(lists: data.lists, selectedId: list.id);
          }),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = context.watch<AppProvider>().restaurants.selected;
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: onBack),
        title: OutlinedButton(
          onPressed: () => _selectList(context),
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.textDark,
            backgroundColor: AppColors.surface,
            side: const BorderSide(color: Color(0xFFE7E8EB)),
            shape: const StadiumBorder(),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  list.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _titleStyle,
                ),
              ),
              const SizedBox(width: 4),
              const Icon(Icons.expand_more, size: 18),
            ],
          ),
        ),
        actions: [
          IconButton(
            tooltip: '新增饭店',
            onPressed: () => _editRestaurant(context, list.id),
            icon: const Icon(Icons.add),
          ),
          _actionInset(context),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: list.restaurants.isEmpty
              ? const Center(child: Text('暂无饭店', style: _secondaryStyle))
              : ListView.separated(
                  padding: _pagePadding,
                  itemCount: list.restaurants.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final record = list.restaurants[index];
                    return _RecordCard(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => _RestaurantDetailPage(
                            listId: list.id,
                            restaurantId: record.id,
                          ),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(record.name, style: _titleStyle),
                                const SizedBox(height: 4),
                                _LocationText(location: record.location),
                                if (record.review.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Text(record.review, style: _secondaryStyle),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          const Icon(
                            Icons.chevron_right,
                            size: 20,
                            color: AppColors.textGrey,
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }
}

class _RestaurantDetailPage extends StatelessWidget {
  const _RestaurantDetailPage({
    required this.listId,
    required this.restaurantId,
  });
  final String listId;
  final String restaurantId;

  Future<void> _deleteRestaurant(
    BuildContext context,
    RestaurantRecord record,
  ) async {
    if (!await _confirmDelete(
      context,
      '删除饭店？',
      '删除“${record.name}”及其中的全部菜品。',
    )) {
      return;
    }
    if (!context.mounted) return;
    final saved = await _trySave(
      context,
      (provider) => provider.updateRestaurants((data) {
        final list = data.lists.firstWhere((item) => item.id == listId);
        return data.replace(
          list.withRestaurants(
            list.restaurants.where((item) => item.id != record.id).toList(),
          ),
        );
      }),
    );
    if (saved && context.mounted) Navigator.pop(context);
  }

  Future<void> _editDish(BuildContext context, [RestaurantDish? dish]) async {
    final provider = context.read<AppProvider>();
    await showDialog<void>(
      context: context,
      builder: (_) => _EditRecordDialog(
        title: dish == null ? '新增菜品' : '编辑菜品',
        nameLabel: '菜品名称',
        name: dish?.name ?? '',
        review: dish?.review ?? '',
        reviewLabel: '评价（可选）',
        maxReviewLength: restaurantDishReviewLimit,
        save: (input) => provider.updateRestaurants((data) {
          final list = data.lists.firstWhere((item) => item.id == listId);
          final restaurant = list.restaurants.firstWhere(
            (item) => item.id == restaurantId,
          );
          if (dish != null &&
              !restaurant.dishes.any((item) => item.id == dish.id)) {
            throw StateError('菜品已不存在');
          }
          final next = RestaurantDish(
            id: dish?.id ?? const Uuid().v4(),
            name: input.name,
            review: input.review,
          );
          final dishes = dish == null
              ? [...restaurant.dishes, next]
              : [
                  for (final item in restaurant.dishes)
                    item.id == dish.id ? next : item,
                ];
          return _replaceRestaurant(data, list, restaurant.withDishes(dishes));
        }),
      ),
    );
  }

  Future<void> _deleteDish(BuildContext context, RestaurantDish dish) async {
    if (!await _confirmDelete(context, '删除菜品？', '删除“${dish.name}”。')) {
      return;
    }
    if (!context.mounted) return;
    await _trySave(
      context,
      (provider) => provider.updateRestaurants((data) {
        final list = data.lists.firstWhere((item) => item.id == listId);
        final record = list.restaurants.firstWhere(
          (item) => item.id == restaurantId,
        );
        return _replaceRestaurant(
          data,
          list,
          record.withDishes(
            record.dishes.where((item) => item.id != dish.id).toList(),
          ),
        );
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = context.watch<AppProvider>().restaurants;
    final list = data.lists.where((item) => item.id == listId).firstOrNull;
    final record = list?.restaurants
        .where((item) => item.id == restaurantId)
        .firstOrNull;
    if (record == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('饭店已不存在', style: _secondaryStyle)),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(record.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: '编辑饭店',
            onPressed: () => _editRestaurant(context, listId, record),
            icon: const Icon(Icons.edit_outlined, size: 21),
          ),
          IconButton(
            tooltip: '删除饭店',
            onPressed: () => _deleteRestaurant(context, record),
            icon: const Icon(Icons.delete_outline, size: 23),
          ),
          _actionInset(context),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: _pagePadding,
            children: [
              _RecordCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _LocationText(location: record.location),
                    if (record.review.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(record.review, style: _secondaryStyle),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  const Expanded(child: Text('值得吃的菜', style: _titleStyle)),
                  IconButton(
                    tooltip: '新增菜品',
                    onPressed: () => _editDish(context),
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
              if (record.dishes.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 48),
                  child: Center(child: Text('暂无菜品', style: _secondaryStyle)),
                ),
              for (final dish in record.dishes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _RecordCard(
                    onTap: () => _editDish(context, dish),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(dish.name, style: _titleStyle),
                              if (dish.review.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(dish.review, style: _secondaryStyle),
                              ],
                            ],
                          ),
                        ),
                        PopupMenuButton<String>(
                          tooltip: '管理菜品',
                          icon: const Icon(Icons.more_horiz, size: 20),
                          onSelected: (action) {
                            if (action == 'edit') {
                              _editDish(context, dish);
                            } else {
                              _deleteDish(context, dish);
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 'edit', child: Text('编辑菜品')),
                            PopupMenuItem(
                              value: 'delete',
                              child: Text(
                                '删除菜品',
                                style: TextStyle(color: AppColors.danger),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

RestaurantData _replaceRestaurant(
  RestaurantData data,
  RestaurantList list,
  RestaurantRecord record,
) => data.replace(
  list.withRestaurants([
    for (final item in list.restaurants) item.id == record.id ? record : item,
  ]),
);

Future<void> _editRestaurant(
  BuildContext context,
  String listId, [
  RestaurantRecord? record,
]) async {
  final provider = context.read<AppProvider>();
  await showDialog<void>(
    context: context,
    builder: (_) => _EditRecordDialog(
      title: record == null ? '新增饭店' : '编辑饭店',
      nameLabel: '饭店名称',
      name: record?.name ?? '',
      location: record?.location ?? '',
      review: record?.review ?? '',
      reviewLabel: '简评（可选）',
      save: (input) => provider.updateRestaurants((data) {
        final list = data.lists.firstWhere((item) => item.id == listId);
        if (record == null) {
          return data.replace(
            list.withRestaurants([
              ...list.restaurants,
              RestaurantRecord(
                id: const Uuid().v4(),
                name: input.name,
                location: input.location,
                review: input.review,
              ),
            ]),
          );
        }
        final current = list.restaurants.firstWhere(
          (item) => item.id == record.id,
        );
        return _replaceRestaurant(
          data,
          list,
          RestaurantRecord(
            id: current.id,
            name: input.name,
            location: input.location,
            review: input.review,
            dishes: current.dishes,
          ),
        );
      }),
    ),
  );
}

Future<bool> _confirmDelete(
  BuildContext context,
  String title,
  String description,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialog) => AppAlertDialog(
        title: Text(title),
        content: Text(description),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('删除', style: TextStyle(color: AppColors.danger)),
          ),
        ],
      ),
    ) ??
    false;

Future<bool> _trySave(
  BuildContext context,
  Future<void> Function(AppProvider) save,
) async {
  try {
    await save(context.read<AppProvider>());
    return true;
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('保存失败，请重试')));
    }
    return false;
  }
}

Widget _actionInset(BuildContext context) => SizedBox(
  width:
      8 +
      (MediaQuery.sizeOf(context).width - 720).clamp(0.0, double.infinity) / 2,
);

class _RecordCard extends StatelessWidget {
  const _RecordCard({required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: Color(0xFFE7E8EB)),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    ),
  );
}

class _LocationText extends StatelessWidget {
  const _LocationText({required this.location});
  final String location;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [
      const Icon(
        Icons.location_on_outlined,
        size: 16,
        color: AppColors.textGrey,
      ),
      const SizedBox(width: 4),
      Expanded(child: Text(location, style: _secondaryStyle)),
    ],
  );
}

typedef _RecordInput = ({String name, String location, String review});

class _EditRecordDialog extends StatefulWidget {
  const _EditRecordDialog({
    required this.title,
    required this.nameLabel,
    required this.name,
    required this.save,
    this.location,
    this.review,
    this.reviewLabel,
    this.maxReviewLength,
  });
  final String title;
  final String nameLabel;
  final String name;
  final String? location;
  final String? review;
  final String? reviewLabel;
  final int? maxReviewLength;
  final Future<void> Function(_RecordInput) save;

  @override
  State<_EditRecordDialog> createState() => _EditRecordDialogState();
}

class _EditRecordDialogState extends State<_EditRecordDialog> {
  late final _name = TextEditingController(text: widget.name);
  late final _location = TextEditingController(text: widget.location);
  late final _review = TextEditingController(text: widget.review);

  @override
  void dispose() {
    _name.dispose();
    _location.dispose();
    _review.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ToolEditDialog(
    title: widget.title,
    fields: (enabled) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextFormField(
          controller: _name,
          enabled: enabled,
          decoration: toolInputDecoration(widget.nameLabel),
          validator: requiredToolText,
          textInputAction: widget.location != null || widget.review != null
              ? TextInputAction.next
              : TextInputAction.done,
        ),
        if (widget.location != null) ...[
          const SizedBox(height: 12),
          TextFormField(
            controller: _location,
            enabled: enabled,
            decoration: toolInputDecoration('位置'),
            validator: requiredToolText,
            textInputAction: TextInputAction.next,
          ),
        ],
        if (widget.review != null) ...[
          const SizedBox(height: 12),
          TextFormField(
            controller: _review,
            enabled: enabled,
            decoration: toolInputDecoration(widget.reviewLabel!),
            minLines: 3,
            maxLines: 5,
            maxLength: widget.maxReviewLength,
            maxLengthEnforcement: MaxLengthEnforcement.enforced,
            textInputAction: TextInputAction.newline,
          ),
        ],
      ],
    ),
    save: () => widget.save((
      name: _name.text.trim(),
      location: _location.text.trim(),
      review: _review.text.trim(),
    )),
  );
}
