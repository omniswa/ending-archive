class UrlResolver {
  const UrlResolver(this.base);

  final Uri base;

  Uri resolve(String raw) {
    final value = raw.trim();
    if (value.isEmpty) {
      throw const FormatException('Empty URL in catalog entry');
    }
    final lower = value.toLowerCase();
    if (lower.startsWith('http://') || lower.startsWith('https://')) {
      return Uri.parse(value);
    }
    final relative = value.replaceFirst(RegExp(r'^/+'), '');
    return base.resolve('./$relative');
  }
}
