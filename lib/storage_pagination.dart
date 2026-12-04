const int storageListingPageSize = 100;

Future<List<T>> fetchAllStoragePages<T>({
  required String bucket,
  required String path,
  required Future<List<T>> Function(int offset, int limit) fetchPage,
  required String Function(T item) itemKey,
  int pageSize = storageListingPageSize,
}) async {
  if (pageSize <= 0) {
    throw ArgumentError.value(
      pageSize,
      'pageSize',
      'Must be greater than zero.',
    );
  }

  final items = <T>[];
  final seenKeys = <String>{};
  var offset = 0;

  while (true) {
    final List<T> page;
    try {
      page = await fetchPage(offset, pageSize);
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        StateError(
          'Failed to list Supabase Storage bucket "$bucket" at path '
          '"${path.isEmpty ? '<root>' : path}" (offset $offset): $error',
        ),
        stackTrace,
      );
    }

    if (page.isEmpty) return items;

    var addedItems = 0;
    for (final item in page) {
      if (seenKeys.add(itemKey(item))) {
        items.add(item);
        addedItems++;
      }
    }

    if (addedItems == 0) {
      throw StateError(
        'Supabase Storage pagination made no progress for bucket "$bucket" '
        'at path "${path.isEmpty ? '<root>' : path}" (offset $offset).',
      );
    }

    if (page.length < pageSize) return items;
    offset += pageSize;
  }
}
