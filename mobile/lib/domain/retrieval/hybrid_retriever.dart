import 'dart:math' as math;

/// Local hybrid retriever combining exact, keyword, and cached cosine similarity.
///
/// Embeddings are keyed externally by `content_hash + embedding_model + embedding_version`
/// so no vector database server is required.
class RetrievalCandidate {
  const RetrievalCandidate({
    required this.id,
    required this.workspaceId,
    required this.title,
    required this.text,
    this.embedding,
    this.updatedAtMs = 0,
  });

  final String id;
  final String workspaceId;
  final String title;
  final String text;
  final List<double>? embedding;
  final int updatedAtMs;
}

class RetrievalResult {
  const RetrievalResult({
    required this.candidate,
    required this.score,
    required this.matchKind,
  });

  final RetrievalCandidate candidate;
  final double score;
  final String matchKind;
}

class HybridRetriever {
  const HybridRetriever._();

  static String embeddingCacheKey({
    required String contentHash,
    required String model,
    required String version,
  }) => '$contentHash::$model::$version';

  static double cosineSimilarity(List<double> a, List<double> b) {
    if (a.isEmpty || b.isEmpty || a.length != b.length) return 0;
    var dot = 0.0;
    var magA = 0.0;
    var magB = 0.0;
    for (var i = 0; i < a.length; i++) {
      dot += a[i] * b[i];
      magA += a[i] * a[i];
      magB += b[i] * b[i];
    }
    final denom = math.sqrt(magA) * math.sqrt(magB);
    return denom == 0 ? 0 : dot / denom;
  }

  static List<RetrievalResult> search({
    required String query,
    required List<RetrievalCandidate> candidates,
    List<double>? queryEmbedding,
    int limit = 25,
  }) {
    final normalized = query.trim().toLowerCase();
    if (normalized.isEmpty) return const [];
    final tokens = normalized
        .split(RegExp(r'\s+'))
        .where((t) => t.length >= 2)
        .toSet();

    final results = <RetrievalResult>[];
    for (final c in candidates) {
      final hay = '${c.title} ${c.text}'.toLowerCase();
      var score = 0.0;
      var kind = 'keyword';

      if (hay.contains(normalized)) {
        score += 1.0;
        kind = 'exact';
      }
      if (tokens.isNotEmpty) {
        final matched = tokens.where(hay.contains).length;
        score += (matched / tokens.length) * 0.7;
      }
      if (queryEmbedding != null && c.embedding != null) {
        final sim = cosineSimilarity(queryEmbedding, c.embedding!);
        if (sim > 0.25) {
          score += sim * 0.9;
          kind = score > 1.0 ? 'hybrid' : 'semantic';
        }
      }
      if (score > 0.05) {
        results.add(
          RetrievalResult(candidate: c, score: score, matchKind: kind),
        );
      }
    }
    results.sort((a, b) => b.score.compareTo(a.score));
    return results.take(limit).toList();
  }
}
