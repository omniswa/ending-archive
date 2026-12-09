/// Turns a catalog `cover` / `file` value into an absolute [Uri].
///
/// Values starting with `http://` or `https://` are used as they are. Anything
/// else is treated as a path below [base].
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
    // Strip leading slashes so "//host/x" cannot silently change the host, and
    // prefix "./" so a colon in a file name is not read as a URI scheme.
    final relative = value.replaceFirst(RegExp(r'^/+'), '');
    return base.resolve('./$relative');
  }
}
