import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/db/app_database.dart';
import '../data/repositories/anything_repository.dart';
import '../services/backend_client.dart';
import 'theme/theme_preferences.dart';

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final repositoryProvider = Provider<AnythingRepository>((ref) {
  return AnythingRepository(ref.watch(appDatabaseProvider));
});

class PreferencesNotifier extends Notifier<ThemePreferences> {
  @override
  ThemePreferences build() {
    _hydrate();
    return const ThemePreferences();
  }

  Future<void> _hydrate() async {
    final loaded = await ref.read(repositoryProvider).loadPreferences();
    state = loaded;
  }

  Future<void> update(ThemePreferences next) async {
    state = next;
    await ref.read(repositoryProvider).savePreferences(next);
  }
}

final preferencesProvider =
    NotifierProvider<PreferencesNotifier, ThemePreferences>(
      PreferencesNotifier.new,
    );

final backendClientProvider = Provider<BackendClient>((ref) {
  final url = ref.watch(preferencesProvider.select((p) => p.backendUrl));
  return BackendClient(baseUrl: url);
});

final backendStatusProvider = FutureProvider<BackendStatus>((ref) async {
  return ref.watch(backendClientProvider).fetchHealth();
});

final workspacesStreamProvider = StreamProvider<List<DecodedWorkspace>>((ref) {
  return ref.watch(repositoryProvider).watchWorkspaces();
});

final workspaceStreamProvider =
    StreamProvider.family<DecodedWorkspace?, String>((ref, id) {
      return ref.watch(repositoryProvider).watchWorkspace(id);
    });

final recordsStreamProvider =
    StreamProvider.family<List<DecodedRecord>, String>((ref, wsId) {
      return ref.watch(repositoryProvider).watchRecords(wsId);
    });

final revisionsStreamProvider = StreamProvider.family<List<Revision>, String>((
  ref,
  wsId,
) {
  return ref.watch(repositoryProvider).watchRevisions(wsId);
});

final rulesStreamProvider = StreamProvider<List<Rule>>((ref) {
  return ref.watch(repositoryProvider).watchRules();
});

final savedSearchesProvider = FutureProvider<List<String>>((ref) {
  return ref.watch(repositoryProvider).loadSavedSearches();
});
