import 'dart:math' as math;

/// Compares the final answers of two solutions without asking an AI.
abstract class PracticeAnswers {
  /// Returns true if the answers are clearly the same, false if they're clearly
  /// different numbers, or null if that can't be decided here.
  ///
  /// This is careful rather than clever: anything unusual returns null.
  static bool? compare(String a, String b) {
    a = normalize(a);
    b = normalize(b);
    if (a.isEmpty || b.isEmpty) return null;
    if (a == b) return true;

    // `v = 5` and `5` can be the same answer, but not `v = 5` and `i = 5`
    final (nameA, valueA) = _splitName(a);
    final (nameB, valueB) = _splitName(b);
    if (nameA != null && nameB != null && nameA != nameB) return null;
    if (valueA == valueB) return true;

    final numberA = _parseQuantity(valueA);
    final numberB = _parseQuantity(valueB);
    if (numberA == null || numberB == null) return null;
    return numberA.compareWith(numberB);
  }

  /// Removes differences in how LaTeX is written that don't change its meaning.
  ///
  /// Upper and lower case are kept, since `mV` and `MV` are different.
  static String normalize(String answer) {
    var s = answer.trim();
    s = s.replaceAll(RegExp(r'^\*\*|\*\*$'), '');
    s = s.replaceAll(RegExp(r'\\?\$'), '').trim();
    s = s.replaceAll(RegExp(r'[.\s]+$'), '');
    final boxed = RegExp(
      r'^\\boxed\{([^{}]*(?:\{[^{}]*\}[^{}]*)*)\}$',
    ).firstMatch(s);
    if (boxed != null) s = boxed[1]!;

    s = s.replaceAll(RegExp(r'(?<!\\)\\!'), '');
    s = s.replaceAll(RegExp(r'(?<!\\)\\[,;: ]|\\q?quad(?![A-Za-z])|~'), ' ');
    s = s.replaceAll(RegExp(r'\\(?:left|right|displaystyle)(?![A-Za-z])'), '');
    s = s.replaceAllMapped(
      RegExp(r'\\(?:text|mathrm|textbf|mathbf|operatorname)\{([^{}]*)\}'),
      (m) => m[1]!,
    );
    s = s.replaceAll(RegExp(r'\\[dt]frac(?![A-Za-z])'), r'\frac');
    s = s.replaceAll(RegExp(r'\\(?:times|cdot)(?![A-Za-z])|[×·⋅]'), '*');
    s = s.replaceAll(RegExp(r'\\(?:approx|simeq)(?![A-Za-z])|[≈≃]'), '=');
    // The first of each is a separate character for the same unit
    s = s.replaceAll(RegExp('\\\\Omega(?![A-Za-z])|\u2126'), '\u03A9');
    s = s.replaceAll(RegExp('\\\\mu(?![A-Za-z])|\u00B5'), '\u03BC');
    s = s.replaceAll(RegExp(r'\^(?:\\circ(?![A-Za-z])|\{\\circ\})'), '°');
    s = s.replaceAll(r'\%', '%');
    s = s.replaceAll(RegExp('[−–]'), '-');

    // Keep spaces that could matter, e.g. `m s` isn't `ms`
    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return s.replaceAll(
      RegExp(r'(?<![A-Za-z0-9]) | (?![A-Za-z0-9])|(?<=\d) (?=[A-Za-z])'),
      '',
    );
  }

  /// Splits `v_{out}=5` into `v_{out}` and `5`.
  static (String? name, String value) _splitName(String s) {
    final match = RegExp(
      r'^(\\?[A-Za-z]+(?:_(?:\{[A-Za-z0-9, ]+\}|[A-Za-z0-9]))?'
      r'(?:[(\[][A-Za-z0-9]*[)\]])?)?=(.+)$',
    ).firstMatch(s);
    return match == null ? (null, s) : (match[1], match[2]!);
  }
}

/// A single number, maybe followed by a unit.
class const _Quantity(
  final double value,

  /// How far off [value] can be because of rounding, or 0 if it's a fraction.
  final double rounding,
  final String unit,
) {
  bool? compareWith(_Quantity other) {
    // Units like mV and V can still be the same answer
    if (unit != other.unit) return null;
    if (value == other.value) return true;
    if (value == 0 || other.value == 0) return null;

    final difference = (value - other.value).abs();
    final relative = difference / math.max(value.abs(), other.value.abs());
    if (relative < 1e-9) return true;
    final allowed = math.max(rounding, other.rounding) * (1 + 1e-9);
    if (difference <= allowed && relative < 0.005) return true;
    return relative > 0.05 ? false : null;
  }
}

final _quantityPattern = RegExp(
  r'^([+-]?)(?:'
  r'\\frac\{(\d+(?:\.\d+)?)\}\{(\d+(?:\.\d+)?)\}'
  r'|(\d+)/(\d+)'
  r'|(\d*\.\d+|\d+)'
  r')'
  r'(?:\*10\^(?:\{([+-]?\d+)\}|(\d)(?!\d))|[eE]([+-]?\d+))?'
  '((?:[A-Za-z\u03A9\u03BC°%\\\\]'
  '(?:[A-Za-z\u03A9\u03BC°%\\\\/*{} ]|\\^\\{-?\\d\\}|\\^\\d)*)?)\$',
);

/// Reads a string that's nothing but a number and maybe a unit.
_Quantity? _parseQuantity(String s) {
  final match = _quantityPattern.firstMatch(s);
  if (match == null) return null;
  final unit = match[10]!;
  // `1/2x` could mean two things
  if (match[4] != null && unit.isNotEmpty) return null;

  final double value;
  var rounding = 0.0;
  if (match[6] case final decimal?) {
    value = double.parse(decimal);
    final dot = decimal.indexOf('.');
    final places = dot < 0 ? 0 : decimal.length - dot - 1;
    rounding = 0.5 * math.pow(10.0, -places);
  } else {
    value =
        double.parse((match[2] ?? match[4])!) /
        double.parse((match[3] ?? match[5])!);
  }
  final exponent = int.tryParse(match[7] ?? match[8] ?? match[9] ?? '0');
  if (exponent == null) return null;
  final scale = math.pow(10.0, exponent).toDouble();
  if (!(value * scale).isFinite) return null;
  return _Quantity(
    (match[1] == '-' ? -value : value) * scale,
    rounding * scale,
    unit,
  );
}
