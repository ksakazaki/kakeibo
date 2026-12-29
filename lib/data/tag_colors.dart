/// The kinds of tags that can have a color.
enum TagKind {
  category('大項目'),
  paymentMethod('支払方法'),
  member('名前');

  /// What the sheet calls this kind.
  final String label;

  const TagKind(this.label);
}

/// What a color belongs to.
///
/// As in the sheet, categories have their name in `category`, and the others in
/// `name`.
typedef TagKey = ({TagKind kind, String category, String name});

/// The key for the color of a category and its subcategories.
TagKey categoryKey(String category) =>
    (kind: TagKind.category, category: category, name: '');

/// The key for the color of a payment method.
TagKey paymentMethodKey(String paymentMethod) =>
    (kind: TagKind.paymentMethod, category: '', name: paymentMethod);

/// The key for the color of a member.
TagKey memberKey(String member) =>
    (kind: TagKind.member, category: '', name: member);

final _hexPattern = RegExp(r'^#?([0-9a-fA-F]{6})$');

/// The color in [text], such as "#1E88E5", as 0xRRGGBB. Null if there is none.
int? parseHexColor(String text) {
  final match = _hexPattern.firstMatch(text);
  return match == null ? null : int.parse(match.group(1)!, radix: 16);
}

/// The color [rgb], given as 0xRRGGBB, in the form "#1E88E5".
String formatHexColor(int rgb) =>
    '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
