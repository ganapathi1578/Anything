/// Safe, non-executable automation rule engine (`Trigger -> Conditions -> Validated Ops`).
library;

class AutomationRule {
  const AutomationRule({
    required this.id,
    required this.name,
    required this.trigger,
    this.conditions = const {},
    this.targetWorkspaceId,
    this.action = 'append_to_workspace',
    this.requiresConfirmation = false,
    this.isEnabled = true,
  });

  final String id;
  final String name;
  final String trigger; // e.g. 'on_ingest'
  final Map<String, dynamic>
  conditions; // e.g. {'domain_signature': 'expense_tracker'}
  final String? targetWorkspaceId;
  final String action; // allowlisted only
  final bool requiresConfirmation;
  final bool isEnabled;
}

class RuleMatch {
  const RuleMatch({required this.rule, required this.targetWorkspaceId});
  final AutomationRule rule;
  final String targetWorkspaceId;
}

class RuleEngine {
  const RuleEngine._();

  static RuleMatch? evaluateIngest({
    required List<AutomationRule> rules,
    required String domainSignature,
    required String sourceKind,
    required String text,
  }) {
    final lowerText = text.toLowerCase();
    for (final rule in rules) {
      if (!rule.isEnabled || rule.trigger != 'on_ingest') continue;
      final target = rule.targetWorkspaceId;
      if (target == null || target.isEmpty) continue;

      final expectedDomain = rule.conditions['domain_signature']?.toString();
      if (expectedDomain != null && expectedDomain != domainSignature) continue;

      final expectedKind = rule.conditions['source_kind']?.toString();
      if (expectedKind != null && expectedKind != sourceKind) continue;

      final keyword = rule.conditions['contains_keyword']
          ?.toString()
          .toLowerCase();
      if (keyword != null &&
          keyword.isNotEmpty &&
          !lowerText.contains(keyword)) {
        continue;
      }

      return RuleMatch(rule: rule, targetWorkspaceId: target);
    }
    return null;
  }
}
