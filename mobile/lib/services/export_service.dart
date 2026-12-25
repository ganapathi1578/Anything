import 'dart:convert';

import 'package:csv/csv.dart';

import '../../data/repositories/anything_repository.dart';
import '../../domain/spec/anything_spec.dart';

/// Deterministic CSV / JSON exporters (no external network calls).
class ExportService {
  const ExportService._();

  static String toCsv(CollectionSpec collection, List<DecodedRecord> records) {
    final headers = collection.fields.map((f) => f.label).toList();
    final rows = <List<dynamic>>[headers];
    for (final rec in records) {
      if (rec.collectionId != collection.id) continue;
      rows.add(collection.fields.map((f) => rec.data[f.id] ?? '').toList());
    }
    return const ListToCsvConverter().convert(rows);
  }

  static String toJson(AnythingSpec spec, List<DecodedRecord> records) {
    return const JsonEncoder.withIndent('  ').convert({
      'spec': spec.toJson(),
      'records': records
          .map(
            (r) => {
              'id': r.id,
              'collection_id': r.collectionId,
              'data': r.data,
              'source_id': r.sourceId,
              'source_locator': r.sourceLocator,
              'manually_edited': r.manuallyEdited,
            },
          )
          .toList(),
    });
  }
}
