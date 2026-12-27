/// Reading config values that may have the wrong type after a hand edit (a port
/// written as text): a cast would throw and hide the whole list.
library;

int? intOf(Object? value) => switch (value) {
      int() => value,
      double() when value.isFinite => value.toInt(),
      String() => int.tryParse(value.trim()),
      _ => null,
    };

bool? boolOf(Object? value) => switch (value) {
      bool() => value,
      String() => bool.tryParse(value.trim(), caseSensitive: false),
      _ => null,
    };
