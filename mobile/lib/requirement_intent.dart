/// Structured requirements understood from a user's natural-language request.
///
/// The model only translates wording into this structure. Meal filtering,
/// feasibility checks, portioning and scheduling remain deterministic on-device.
class RequirementIntent {
  const RequirementIntent({
    this.people,
    this.dishCount,
    this.budgetCents,
    this.scene,
    this.spiceLevel,
    this.tastes = const [],
    this.excludeTerms = const [],
    this.includeIngredients = const [],
    this.keywords = const [],
    this.mustHaveCourses = const [],
    this.minVegetables,
    this.maxMinutes,
    this.serveInMinutes,
    this.quick = false,
    this.goal,
    this.skill,
    this.meatless = false,
    this.vegan = false,
    this.skipStaple = false,
    this.skipVegetable = false,
    this.mealIdeas = false,
    this.evidence = const {},
    this.needsClarification = const [],
  });

  static const scenes = {'家常', '朋友小聚', '正式招待'};
  static const spiceLevels = {'none', 'mild', 'medium', 'hot'};
  static const tasteValues = {'酸甜', '酸辣', '酱香', '蒜香', '咖喱', '清淡'};
  static const courseValues = {'soup', 'staple', 'vegetable', 'protein'};
  static const goals = {'减脂', '清淡', '高蛋白', '控糖'};

  final int? people;
  final int? dishCount;
  final int? budgetCents;
  final String? scene;
  final String? spiceLevel;
  final List<String> tastes;
  final List<String> excludeTerms;
  final List<String> includeIngredients;
  final List<String> keywords;
  final List<String> mustHaveCourses;
  final int? minVegetables;
  final int? maxMinutes;
  final int? serveInMinutes;
  final bool quick;
  final String? goal;
  final String? skill;
  final bool meatless;
  final bool vegan;
  final bool skipStaple;
  final bool skipVegetable;
  final bool mealIdeas;
  final Map<String, String> evidence;
  final List<String> needsClarification;

  factory RequirementIntent.fromJson(Map<String, dynamic> json) {
    int? boundedInt(Object? value, int low, int high) =>
        value is int && value >= low && value <= high ? value : null;

    List<String> texts(
      Object? value, {
      required int limit,
      required int maxLength,
    }) {
      if (value is! List) return const [];
      final out = <String>[];
      for (final item in value) {
        if (item is! String) continue;
        final text = item.trim();
        if (text.isEmpty || text.length > maxLength || out.contains(text)) {
          continue;
        }
        out.add(text);
        if (out.length >= limit) break;
      }
      return out;
    }

    String? choice(Object? value, Set<String> allowed) =>
        value is String && allowed.contains(value) ? value : null;

    final scene = choice(json['scene'], scenes);
    final spice = choice(json['spice_level'], spiceLevels);
    final tastes = texts(
      json['tastes'],
      limit: 8,
      maxLength: 6,
    ).where(tasteValues.contains).toList(growable: false);
    final mustCourses = texts(
      json['must_have_courses'],
      limit: 4,
      maxLength: 16,
    ).where(courseValues.contains).toList(growable: false);
    final evidenceRaw = json['evidence'];
    final evidence = <String, String>{};
    if (evidenceRaw is Map) {
      for (final entry in evidenceRaw.entries) {
        if (entry.key is! String || entry.value is! String) continue;
        final value = (entry.value as String).trim();
        if (value.isEmpty || value.length > 80) continue;
        evidence[entry.key as String] = value;
        if (evidence.length >= 12) break;
      }
    }
    final quick = json['quick'] == true;
    final minVegetables = boundedInt(json['min_vegetables'], 1, 6);
    final maxMinutes = boundedInt(json['max_minutes'], 5, 480);
    final serveIn = boundedInt(json['serve_in_minutes'], 5, 480);
    return RequirementIntent(
      people: boundedInt(json['people'], 1, 16),
      dishCount: boundedInt(json['dish_count'], 1, 8),
      budgetCents: boundedInt(json['budget_cents'], 1, 10000000),
      scene: scene,
      spiceLevel: spice,
      tastes: tastes,
      excludeTerms: texts(json['exclude_terms'], limit: 16, maxLength: 6),
      includeIngredients: texts(
        json['include_ingredients'],
        limit: 8,
        maxLength: 8,
      ),
      keywords: texts(json['keywords'], limit: 8, maxLength: 12),
      mustHaveCourses: mustCourses,
      minVegetables: minVegetables,
      maxMinutes: maxMinutes,
      serveInMinutes: serveIn,
      quick:
          quick ||
          (maxMinutes != null && maxMinutes <= 30) ||
          (serveIn != null && serveIn <= 45),
      goal: choice(json['goal'], goals),
      skill: json['skill'] == '轻松' ? '轻松' : null,
      meatless: json['meatless'] == true,
      vegan: json['vegan'] == true,
      skipStaple: json['skip_staple'] == true,
      skipVegetable: json['skip_vegetable'] == true,
      mealIdeas: json['meal_ideas'] == true,
      evidence: Map.unmodifiable(evidence),
      needsClarification: texts(
        json['needs_clarification'],
        limit: 3,
        maxLength: 100,
      ),
    );
  }

  RequirementIntent applyDirection(String direction) {
    Set<String> addTaste(String taste) => {...tastes, taste};
    List<String> addKeyword(String keyword) =>
        keywords.contains(keyword) ? keywords : [...keywords, keyword];
    List<String> addCourse(String course) => mustHaveCourses.contains(course)
        ? mustHaveCourses
        : [...mustHaveCourses, course];
    var nextGoal = goal;
    var nextSkill = skill;
    var nextQuick = quick;
    var nextTastes = tastes;
    var nextKeywords = keywords;
    var nextCourses = mustHaveCourses;
    switch (direction) {
      case '清爽家常':
        nextGoal = '清淡';
        nextTastes = addTaste('清淡').toList();
        break;
      case '想吃下饭的菜':
        nextKeywords = addKeyword('下饭');
        break;
      case '想吃酸甜口':
        nextTastes = addTaste('酸甜').toList();
        break;
      case '搭一点主食':
        nextCourses = addCourse('staple');
        break;
      case '以家常炒菜为主':
        nextKeywords = addKeyword('家常');
        break;
      case '做法尽量简单省时':
        nextSkill = '轻松';
        nextQuick = true;
        break;
    }
    return RequirementIntent(
      people: people,
      dishCount: dishCount,
      budgetCents: budgetCents,
      scene: scene,
      spiceLevel: spiceLevel,
      tastes: nextTastes,
      excludeTerms: excludeTerms,
      includeIngredients: includeIngredients,
      keywords: nextKeywords,
      mustHaveCourses: nextCourses,
      minVegetables: minVegetables,
      maxMinutes: maxMinutes,
      serveInMinutes: serveInMinutes,
      quick: nextQuick,
      goal: nextGoal,
      skill: nextSkill,
      meatless: meatless,
      vegan: vegan,
      skipStaple: skipStaple,
      skipVegetable: skipVegetable,
      mealIdeas: mealIdeas,
      evidence: evidence,
      needsClarification: needsClarification,
    );
  }

  /// 返回剥离预算字段及预算依据后的纯净结构化意图（保留原始请求中的软性偏好）。
  RequirementIntent withoutBudget() {
    if (budgetCents == null && !evidence.containsKey('budget_cents')) {
      return this;
    }
    final cleanedEvidence = Map<String, String>.of(evidence)
      ..remove('budget_cents');
    return RequirementIntent(
      people: people,
      dishCount: dishCount,
      budgetCents: null,
      scene: scene,
      spiceLevel: spiceLevel,
      tastes: tastes,
      excludeTerms: excludeTerms,
      includeIngredients: includeIngredients,
      keywords: keywords,
      mustHaveCourses: mustHaveCourses,
      minVegetables: minVegetables,
      maxMinutes: maxMinutes,
      serveInMinutes: serveInMinutes,
      quick: quick,
      goal: goal,
      skill: skill,
      meatless: meatless,
      vegan: vegan,
      skipStaple: skipStaple,
      skipVegetable: skipVegetable,
      mealIdeas: mealIdeas,
      evidence: Map.unmodifiable(cleanedEvidence),
      needsClarification: needsClarification,
    );
  }

  Map<String, Object> toJson({bool includeBudget = false}) {
    final safeEvidence = includeBudget
        ? evidence
        : {
            for (final entry in evidence.entries)
              if (entry.key != 'budget_cents') entry.key: entry.value,
          };
    return {
      'people': ?people,
      'dish_count': ?dishCount,
      if (includeBudget && budgetCents != null) 'budget_cents': budgetCents!,
      'scene': ?scene,
      'spice_level': ?spiceLevel,
      if (tastes.isNotEmpty) 'tastes': tastes,
      if (excludeTerms.isNotEmpty) 'exclude_terms': excludeTerms,
      if (includeIngredients.isNotEmpty)
        'include_ingredients': includeIngredients,
      if (keywords.isNotEmpty) 'keywords': keywords,
      if (mustHaveCourses.isNotEmpty) 'must_have_courses': mustHaveCourses,
      'min_vegetables': ?minVegetables,
      'max_minutes': ?maxMinutes,
      'serve_in_minutes': ?serveInMinutes,
      if (quick) 'quick': true,
      'goal': ?goal,
      'skill': ?skill,
      if (meatless) 'meatless': true,
      if (vegan) 'vegan': true,
      if (skipStaple) 'skip_staple': true,
      if (skipVegetable) 'skip_vegetable': true,
      if (mealIdeas) 'meal_ideas': true,
      if (safeEvidence.isNotEmpty) 'evidence': safeEvidence,
      if (needsClarification.isNotEmpty)
        'needs_clarification': needsClarification,
    };
  }
}
