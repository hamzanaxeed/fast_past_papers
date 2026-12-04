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

  test('reuses cached folder listings until forced or invalidated', () async {
    var requests = 0;
    final provider = PastPaperProvider(
      folderListOverride: (_, path) async {
        requests++;
        return [_fileObject('item_$requests.pdf')];
      },
    );

    final first = await provider.getFolderListing('pastpapers', 'year_folder');
    final cached = await provider.getFolderListing('pastpapers', 'year_folder');
    final refreshed = await provider.getFolderListing(
      'pastpapers',
      'year_folder',
      force: true,
    );
    provider.invalidateStoragePath('pastpapers', 'year_folder/new.pdf');
    final invalidated = await provider.getFolderListing(
      'pastpapers',
      'year_folder',
    );

    expect(first.single.name, 'item_1.pdf');
    expect(cached.single.name, 'item_1.pdf');
    expect(refreshed.single.name, 'item_2.pdf');
    expect(invalidated.single.name, 'item_3.pdf');
    expect(requests, 3);
  });

  test('coalesces concurrent requests for the same folder', () async {
    final response = Completer<List<FileObject>>();
    var requests = 0;
    final provider = PastPaperProvider(
      folderListOverride: (_, _) {
        requests++;
        return response.future;
      },
    );

    final first = provider.getFolderListing('pastpapers', '');
    final second = provider.getFolderListing('pastpapers', '');
    expect(requests, 1);
    response.complete([_fileObject('shared.pdf')]);

    final results = await Future.wait([first, second]);
    expect(results[0].single.fullPath, 'shared.pdf');
    expect(results[1].single.fullPath, 'shared.pdf');
  });

  test('does not cache failed listings', () async {
    var requests = 0;
    final provider = PastPaperProvider(
      folderListOverride: (_, _) async {
        requests++;
        if (requests == 1) throw StateError('temporary listing failure');
        return [_fileObject('retried.pdf')];
      },
    );

    await expectLater(
      provider.getFolderListing('pastpapers', 'folder'),
      throwsA(isA<StateError>()),
    );
    final retried = await provider.getFolderListing('pastpapers', 'folder');

    expect(retried.single.name, 'retried.pdf');
    expect(requests, 2);
  });

  test('does not cache invalidated in-flight listings', () async {
    final oldResponse = Completer<List<FileObject>>();
    final newResponse = Completer<List<FileObject>>();
    var requests = 0;
    final provider = PastPaperProvider(
      folderListOverride: (_, _) {
        requests++;
        if (requests == 1) return oldResponse.future;
        if (requests == 2) return newResponse.future;
        throw StateError('A successful fresh result should be cached');
      },
    );

    final staleRequest = provider.getFolderListing('pastpapers', 'folder');
    provider.invalidateFolder('pastpapers', 'folder');
    final currentRequest = provider.getFolderListing('pastpapers', 'folder');
    newResponse.complete([_fileObject('current.pdf')]);
    await currentRequest;
    oldResponse.complete([_fileObject('stale.pdf')]);
    await staleRequest;

    final cached = await provider.getFolderListing('pastpapers', 'folder');
    expect(cached.single.name, 'current.pdf');
    expect(requests, 2);
  });

  test('stops recursive search after its query becomes obsolete', () async {
    final rootResponse = Completer<List<FileObject>>();
    final requestedPaths = <String>[];
    final provider = PastPaperProvider(
      folderListOverride: (_, path) {
        requestedPaths.add(path);
        return path.isEmpty
            ? rootResponse.future
            : Future.value([_fileObject('needle.pdf')]);
      },
    );
    final controller = StreamController<FolderFile>();
    final resultsFuture = controller.stream.toList();
    var isCurrent = true;

    final search = provider.searchAllRealtimeStream(
      'needle',
      controller,
      isCurrent: () => isCurrent,
    );
    isCurrent = false;
    rootResponse.complete([_fileObject('nested_folder')]);
    await search;

    expect(await resultsFuture, isEmpty);
    expect(requestedPaths, ['']);
  });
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
