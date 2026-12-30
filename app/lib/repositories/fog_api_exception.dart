class FogApiException implements Exception {
  FogApiException(this.status, this.code);

  final int status;
  final String code;

  bool get retryable => status == 0 || status == 429 || status >= 500;

  @override
  String toString() => switch (status) {
    401 || 403 => 'Your session is not authorized. Sign in again and retry.',
    404 || 410 => 'This Fog no longer exists. Refresh the timeline.',
    412 =>
      'This Fog changed elsewhere. Your text is still here; copy it before cancelling, then reopen the latest version.',
    413 => 'This Fog is too long (limit: 16 KiB of UTF-8 text).',
    422 => 'Enter non-blank text without invisible NUL characters.',
    _ => 'Could not reach or save to Fogdrop. Please retry.',
  };
}
