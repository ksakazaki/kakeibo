import 'item.dart';

/// The fields by which items can be shown or hidden.
enum FilterField {
  category,
  paymentMethod,
  member;

  /// The value of this field in [item].
  String valueOf(Item item) => switch (this) {
    category => item.category,
    paymentMethod => item.paymentMethod,
    member => item.payer,
  };
}

/// The choice of which items to show.
///
/// An item is shown if none of its values are hidden. Items whose field is
/// blank can't be hidden by that field.
final class ItemFilter {
  final Map<FilterField, Set<String>> _hidden;

  /// Creates a filter that shows everything, unless given hidden values.
  const ItemFilter([this._hidden = const {}]);

  Set<String> _hiddenIn(FilterField field) => _hidden[field] ?? const {};

  /// Whether items with [value] in [field] are hidden.
  bool isHidden(FilterField field, String value) =>
      _hiddenIn(field).contains(value);

  /// Whether [item] is shown.
  bool allows(Item item) =>
      !FilterField.values.any((field) => isHidden(field, field.valueOf(item)));

  /// This filter with [value] shown if it was hidden, or hidden if it was
  /// shown.
  ItemFilter toggled(FilterField field, String value) => ItemFilter({
    ..._hidden,
    field: isHidden(field, value)
        ? _hiddenIn(field).difference({value})
        : {..._hiddenIn(field), value},
  });

  /// This filter adjusted to [oldValue] having become [newValue].
  ItemFilter renamed(FilterField field, String oldValue, String newValue) =>
      isHidden(field, oldValue)
      ? ItemFilter({
          ..._hidden,
          field: {
            ..._hiddenIn(field).difference({oldValue}),
            newValue,
          },
        })
      : this;
}
