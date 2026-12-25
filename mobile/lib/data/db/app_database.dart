import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'app_database.g.dart';

/// Original ingested information with SHA-256 content hash for exact deduplication.
class Sources extends Table {
  TextColumn get id => text()();
  TextColumn get kind => text()(); // text | csv | image | pdf | audio | manual
  TextColumn get contentHash => text()();
  TextColumn get title => text()();
  TextColumn get rawText => text().withDefault(const Constant(''))();
  TextColumn get localPath => text().nullable()();
  TextColumn get detectedLanguage => text().withDefault(const Constant('en'))();
  BoolColumn get isSample => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Persistent reusable application workspace storing AnythingSpec as source of truth.
class Workspaces extends Table {
  TextColumn get id => text()();
  TextColumn get parentId => text().nullable()();
  TextColumn get appDefinitionId => text().nullable()();
  TextColumn get domainSignature => text()();
  TextColumn get title => text()();
  TextColumn get description => text().withDefault(const Constant(''))();
  TextColumn get icon => text().withDefault(const Constant('apps'))();
  TextColumn get accentColor => text().nullable()();
  TextColumn get languageOverride => text().nullable()();
  TextColumn get specJson => text()();
  IntColumn get specVersion => integer().withDefault(const Constant(1))();
  BoolColumn get isPinned => boolean().withDefault(const Constant(false))();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();
  BoolColumn get isSample => boolean().withDefault(const Constant(false))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Structured records with provenance and manual-edit protection.
class AppRecords extends Table {
  @override
  String get tableName => 'records';

  TextColumn get id => text()();
  TextColumn get workspaceId => text()();
  TextColumn get collectionId => text()();
  TextColumn get dataJson => text()();
  TextColumn get translationsJson => text().withDefault(const Constant('{}'))();
  TextColumn get sourceId => text().nullable()();
  TextColumn get sourceLocator =>
      text().withDefault(const Constant('manual'))();
  RealColumn get confidence => real().withDefault(const Constant(1.0))();
  BoolColumn get manuallyEdited =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();
  BoolColumn get isSample => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Relationships connecting workspaces/collections/records (e.g. timetable <-> syllabus).
class Relations extends Table {
  TextColumn get id => text()();
  TextColumn get fromType => text()();
  TextColumn get fromId => text()();
  TextColumn get toType => text()();
  TextColumn get toId => text()();
  TextColumn get relationType => text()();
  RealColumn get confidence => real().withDefault(const Constant(1.0))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Contextual comments attached to components, records, collections, workspaces, or app.
class Comments extends Table {
  TextColumn get id => text()();
  TextColumn get scopeType => text()();
  TextColumn get scopeId => text()();
  TextColumn get commentText => text()();
  BoolColumn get isPersistent => boolean().withDefault(const Constant(false))();
  TextColumn get summary => text().withDefault(const Constant(''))();
  TextColumn get status => text().withDefault(const Constant('applied'))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Persistent user, theme, language, and saved-view preferences.
class Preferences extends Table {
  TextColumn get prefKey => text()();
  TextColumn get valueJson => text()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {prefKey};
}

/// Safe automation rules (`Trigger -> Conditions -> Validated Operations`).
class Rules extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get trigger => text()();
  TextColumn get conditionsJson => text().withDefault(const Constant('{}'))();
  TextColumn get targetWorkspaceId => text().nullable()();
  TextColumn get action =>
      text().withDefault(const Constant('append_to_workspace'))();
  BoolColumn get requiresConfirmation =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get isEnabled => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Deterministic undo and version snapshots for workspaces.
class Revisions extends Table {
  TextColumn get id => text()();
  TextColumn get scopeType => text()();
  TextColumn get scopeId => text()();
  TextColumn get summary => text()();
  TextColumn get beforeSpecJson => text()();
  TextColumn get afterSpecJson => text()();
  BoolColumn get canUndo => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Cached local embeddings keyed by content_hash + embedding_model + embedding_version.
class CachedEmbeddings extends Table {
  TextColumn get cacheKey => text()();
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  TextColumn get model => text()();
  TextColumn get version => text()();
  TextColumn get vectorJson => text()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {cacheKey};
}

/// Persistent translation cache so dynamic UI labels are never re-translated.
class TranslationCache extends Table {
  TextColumn get cacheKey => text()();
  TextColumn get targetLang => text()();
  TextColumn get translatedText => text()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {cacheKey};
}

/// Normalized knowledge-graph entities with stable IDs and aliases.
class Entities extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text()();
  TextColumn get canonicalName => text()();
  TextColumn get entityType => text().withDefault(const Constant('concept'))();
  TextColumn get aliasesJson => text().withDefault(const Constant('[]'))();
  TextColumn get attributesJson => text().withDefault(const Constant('{}'))();
  TextColumn get sourceId => text().nullable()();
  RealColumn get confidence => real().withDefault(const Constant(0.9))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Searchable source chunks for bounded hybrid context retrieval.
class DocumentChunks extends Table {
  TextColumn get id => text()();
  TextColumn get sourceId => text()();
  IntColumn get chunkIndex => integer()();
  TextColumn get locator => text().withDefault(const Constant('chunk:0'))();
  TextColumn get chunkText => text()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DriftDatabase(
  tables: [
    Sources,
    Workspaces,
    AppRecords,
    Relations,
    Comments,
    Preferences,
    Rules,
    Revisions,
    CachedEmbeddings,
    TranslationCache,
    Entities,
    DocumentChunks,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      await _ensurePhase2Tables(m);
    },
    beforeOpen: (details) async {
      // Idempotent guard so pre-existing Web/Android DBs always have v2+ tables.
      await _ensurePhase2Tables(createMigrator());
    },
  );

  Future<void> _ensurePhase2Tables(Migrator m) async {
    final existing = await customSelect(
      "SELECT name FROM sqlite_master WHERE type='table'",
    ).get();
    final names = existing.map((r) => r.read<String>('name')).toSet();
    if (!names.contains('entities')) {
      await m.createTable(entities);
    }
    if (!names.contains('document_chunks')) {
      await m.createTable(documentChunks);
    }
  }

  static QueryExecutor _openConnection() {
    return driftDatabase(
      name: 'anything_app_db',
      web: DriftWebOptions(
        sqlite3Wasm: Uri.parse('sqlite3.wasm'),
        driftWorker: Uri.parse('drift_worker.js'),
      ),
    );
  }
}
