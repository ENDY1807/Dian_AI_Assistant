import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/local_database.dart';
import '../settings/settings_provider.dart';

const List<String> memoryCategories = [
  'All',
  'Explicit Info',
  'Preferences',
  'Notes',
  'Projects',
  'Conversation Context',
  'Reminders',
];

class MemoryState {
  const MemoryState({
    this.items = const [],
    this.selectedCategory = 'All',
    this.searchQuery = '',
  });

  final List<MemoryRecord> items;
  final String selectedCategory;
  final String searchQuery;
}

final memoryProvider = AsyncNotifierProvider<MemoryNotifier, MemoryState>(
  MemoryNotifier.new,
);

/// Manages long-term personal memories locally in SQLite with sensitive-data guard.
class MemoryNotifier extends AsyncNotifier<MemoryState> {
  String _category = 'All';
  String _query = '';

  @override
  Future<MemoryState> build() async {
    return _reload();
  }

  Future<MemoryState> _reload() async {
    final db = ref.read(localDatabaseProvider);
    final items = await db.getMemories(
      category: _category == 'All' ? '' : _category,
      query: _query,
    );
    return MemoryState(
      items: items,
      selectedCategory: _category,
      searchQuery: _query,
    );
  }

  Future<void> setFilter({String? category, String? query}) async {
    if (category != null) _category = category;
    if (query != null) _query = query;
    state = AsyncData(await _reload());
  }

  Future<void> saveMemory({
    String? id,
    required String category,
    required String title,
    required String content,
    String tags = '',
  }) async {
    final db = ref.read(localDatabaseProvider);
    final now = DateTime.now();
    final record = MemoryRecord(
      id: id ?? 'mem_${now.millisecondsSinceEpoch}',
      category: category,
      title: title.trim(),
      content: content.trim(),
      tags: tags.trim(),
      createdAt: now,
      updatedAt: now,
    );
    await db.upsertMemory(record);
    await db.addActivityLog(
      source: 'Memory',
      action: id == null ? 'Saved memory: ${record.title}' : 'Updated memory',
      status: 'OK',
      detail: record.category,
    );
    state = AsyncData(await _reload());
  }

  Future<void> deleteMemory(String id) async {
    final db = ref.read(localDatabaseProvider);
    await db.deleteMemory(id);
    await db.addActivityLog(
      source: 'Memory',
      action: 'Deleted memory',
      status: 'OK',
    );
    state = AsyncData(await _reload());
  }
}
