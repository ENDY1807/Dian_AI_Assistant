import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../core/constants/app_constants.dart';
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

/// Manages long-term personal memories locally in SQLite and syncs with DIAN Backend / Supabase.
class MemoryNotifier extends AsyncNotifier<MemoryState> {
  String _category = 'All';
  String _query = '';

  @override
  Future<MemoryState> build() async {
    await _syncFromBackend();
    return _reload();
  }

  Future<void> _syncFromBackend() async {
    try {
      final settings = await ref.read(settingsProvider.future);
      if (settings.offlineModeForced || settings.backendUrl.trim().isEmpty) {
        return;
      }
      final secure = ref.read(secureStorageProvider);
      final token = (await secure.read(AppConstants.secureBackendToken)) ?? '';
      if (token.isEmpty) return;

      final resp = await http.get(
        Uri.parse(AppConstants.backendEndpoint(settings.backendUrl, '/memories')),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 4));
      if (resp.statusCode != 200) return;

      final list = jsonDecode(resp.body) as List<dynamic>;
      final db = ref.read(localDatabaseProvider);
      for (final item in list.cast<Map<String, dynamic>>()) {
        final created = DateTime.tryParse((item['created_at'] ?? '').toString()) ??
            DateTime.now();
        final updated = DateTime.tryParse((item['updated_at'] ?? '').toString()) ??
            DateTime.now();
        await db.upsertMemory(
          MemoryRecord(
            id: (item['id'] ?? '').toString(),
            category: (item['category'] ?? 'Notes').toString(),
            title: (item['title'] ?? '').toString(),
            content: (item['content'] ?? '').toString(),
            tags: (item['tags'] ?? '').toString(),
            createdAt: created,
            updatedAt: updated,
          ),
        );
      }
    } catch (_) {
      // Offline-first: ignore sync failure and keep local SQLite working.
    }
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

    // Best-effort sync to Supabase / Backend so AI recalls it across devices.
    try {
      final settings = await ref.read(settingsProvider.future);
      final token = (await ref
              .read(secureStorageProvider)
              .read(AppConstants.secureBackendToken)) ??
          '';
      if (!settings.offlineModeForced &&
          settings.backendUrl.trim().isNotEmpty &&
          token.isNotEmpty &&
          id == null) {
        await http
            .post(
              Uri.parse(
                  AppConstants.backendEndpoint(settings.backendUrl, '/memories')),
              headers: {
                'Authorization': 'Bearer $token',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({
                'category': record.category,
                'title': record.title,
                'content': record.content,
                'tags': record.tags,
              }),
            )
            .timeout(const Duration(seconds: 4));
      }
    } catch (_) {}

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
