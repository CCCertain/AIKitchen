import 'dart:math' as math;

/// Weighted multinomial Naive Bayes with the catalog as the cold-start prior.
class PreferenceRanker {
  PreferenceRanker(
    Map<String, Set<String>> features, {
    required Set<String> favorites,
    required Set<String> lessLiked,
    required Map<String, int> cooked,
  }) : _features = features {
    if (favorites.isEmpty && lessLiked.isEmpty && cooked.isEmpty) return;
    for (final tokens in features.values) {
      for (final token in tokens) {
        _prior.update(token, (count) => count + 1, ifAbsent: () => 1);
        _priorTotal++;
      }
    }
    for (final id in {...lessLiked, ...favorites, ...cooked.keys}) {
      final tokens = features[id];
      if (tokens == null || tokens.isEmpty) continue;
      final negative = lessLiked.contains(id);
      final weight = negative
          ? 3
          : (favorites.contains(id) ? 3 : 0) + (cooked[id] ?? 0).clamp(0, 3);
      if (weight == 0) continue;
      _observed += weight;
      final counts = negative ? _negative : _positive;
      final share = weight / tokens.length;
      for (final token in tokens) {
        counts.update(token, (count) => count + share, ifAbsent: () => share);
      }
      if (negative) {
        _negativeTotal += weight;
      } else {
        _positiveTotal += weight;
      }
    }
  }

  final Map<String, Set<String>> _features;
  final _prior = <String, int>{};
  final _positive = <String, double>{};
  final _negative = <String, double>{};
  var _priorTotal = 0;
  var _observed = 0;
  var _positiveTotal = 0;
  var _negativeTotal = 0;

  bool get hasFeedback => _observed > 0;

  int score(String recipeId) {
    final tokens = _features[recipeId];
    if (!hasFeedback || tokens == null || tokens.isEmpty) return 0;
    const priorWeight = 10.0;
    var odds = 0.0;
    for (final token in tokens) {
      final prior = priorWeight * _prior[token]! / _priorTotal;
      final positive =
          ((_positive[token] ?? 0) + prior) / (_positiveTotal + priorWeight);
      final negative =
          ((_negative[token] ?? 0) + prior) / (_negativeTotal + priorWeight);
      odds += math.log(positive / negative);
    }
    final confidence = _observed / (_observed + 4);
    return (odds / tokens.length * confidence * 48).round().clamp(-36, 36);
  }
}
