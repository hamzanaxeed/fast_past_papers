import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:fast_past_papers/getfiles.dart';
import 'package:fast_past_papers/storage_pagination.dart';

void main() {
  group('fetchAllStoragePages', () {
    test('returns a listing smaller than one page', () async {
      final offsets = <int>[];
      final result = await _fetchInts(
        List<int>.generate(10, (index) => index),
        offsets,
      );

      expect(result, hasLength(10));
      expect(offsets, [0]);
    });

    test('fetches an empty folder once', () async {
      final offsets = <int>[];
      final result = await _fetchInts([], offsets);

      expect(result, isEmpty);
      expect(offsets, [0]);
    });

    test(
      'fetches an exact page and then confirms the listing is complete',
      () async {
        final offsets = <int>[];
        final result = await _fetchInts(
          List<int>.generate(storageListingPageSize, (index) => index),
          offsets,
        );

        expect(result, hasLength(storageListingPageSize));
        expect(offsets, [0, storageListingPageSize]);
      },
    );

    test('includes entries beyond the first page', () async {
      final offsets = <int>[];
      final result = await _fetchInts(
        List<int>.generate(storageListingPageSize + 1, (index) => index),
        offsets,
      );

      expect(result, hasLength(storageListingPageSize + 1));
      expect(result.last, storageListingPageSize);
      expect(offsets, [0, storageListingPageSize]);
    });

    test(
      'fetches multiple pages and includes the final partial page',
      () async {
        final offsets = <int>[];
        final expectedCount = storageListingPageSize * 2 + 37;
        final result = await _fetchInts(
          List<int>.generate(expectedCount, (index) => index),
          offsets,
        );

        expect(result, hasLength(expectedCount));
        expect(result.last, expectedCount - 1);
        expect(offsets, [
          0,
          storageListingPageSize,
          storageListingPageSize * 2,
        ]);
      },
    );

    test(
      'fails with bucket, path, and offset when a later page fails',
      () async {
        final result = fetchAllStoragePages<int>(
          bucket: 'pastpapers',
          path: 'year_folder',
          fetchPage: (offset, limit) async {
            if (offset > 0) throw Exception('network unavailable');
            return List<int>.generate(limit, (index) => index);
          },
          itemKey: (item) => item.toString(),
        );

        await expectLater(
          result,
          throwsA(
            isA<StateError>().having(
              (error) => error.toString(),
              'message',
              allOf(
                contains('pastpapers'),
                contains('year_folder'),
                contains('offset $storageListingPageSize'),
                contains('network unavailable'),
              ),
            ),
          ),
        );
      },
    );

    test(
      'stops if a server repeats a page despite an advanced offset',
      () async {
        var requests = 0;
        final result = fetchAllStoragePages<int>(
          bucket: 'pastpapers',
          path: '',
          fetchPage: (offset, limit) async {
            requests++;
            return List<int>.generate(limit, (index) => index);
          },
          itemKey: (item) => item.toString(),
        );

        await expectLater(result, throwsA(isA<StateError>()));
        expect(requests, 2);
      },
    );
  });

  test(
    'recursive search finds a match inside a folder beyond the first page',
    () async {
      final rootItems = [
        for (var index = 0; index < storageListingPageSize; index++)
          _fileObject('paper_$index.pdf'),
        _fileObject('nested_folder'),
      ];
      final requestedPages = <String>[];

      final provider = PastPaperProvider(
        folderListOverride: (bucket, path) {
          final folderItems = path.isEmpty
              ? rootItems
              : path == 'nested_folder'
              ? [_fileObject('needle.pdf')]
              : <FileObject>[];
          return fetchAllStoragePages<FileObject>(
            bucket: bucket,
            path: path,
            fetchPage: (offset, limit) async {
              requestedPages.add('$path:$offset');
              return folderItems.skip(offset).take(limit).toList();
            },
            itemKey: (item) => item.name,
          );
        },
      );
      final controller = StreamController<FolderFile>();
      final resultsFuture = controller.stream.toList();

      await provider.searchAllRealtimeStream('needle', controller);
      final results = await resultsFuture;

      expect(results, hasLength(1));
      expect(results.single.fullPath, 'nested_folder/needle.pdf');
      expect(requestedPages, contains(':$storageListingPageSize'));
      expect(requestedPages, contains('nested_folder:0'));
    },
  );
}

Future<List<int>> _fetchInts(List<int> source, List<int> requestedOffsets) {
  return fetchAllStoragePages<int>(
    bucket: 'pastpapers',
    path: 'papers_folder',
    fetchPage: (offset, limit) async {
      requestedOffsets.add(offset);
      return source.skip(offset).take(limit).toList();
    },
    itemKey: (item) => item.toString(),
  );
}

FileObject _fileObject(String name) {
  return FileObject(
    name: name,
    bucketId: 'pastpapers',
    owner: null,
    id: name,
    updatedAt: null,
    createdAt: null,
    lastAccessedAt: null,
    metadata: name.endsWith('_folder') ? null : {'mimetype': 'application/pdf'},
    buckets: null,
  );
}
