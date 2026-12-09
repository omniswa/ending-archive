/// An error with a message that is safe to show to the reader.
sealed class Failure implements Exception {
  const Failure(this.message);

  final String message;

  @override
  String toString() => message;
}

final class CatalogUnavailable extends Failure {
  const CatalogUnavailable([
    super.message = 'The archive could not be reached.',
  ]);
}

final class DownloadFailed extends Failure {
  const DownloadFailed([
    super.message = 'Download failed. Check your connection and try again.',
  ]);
}

final class DownloadCancelled extends Failure {
  const DownloadCancelled([super.message = 'Download cancelled.']);
}
