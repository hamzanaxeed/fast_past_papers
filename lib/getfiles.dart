import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'main.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'dart:io';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'dart:async';
import 'package:path/path.dart' as p; // <-- Add this import
import 'app_theme.dart'; // <-- Add this import
import 'log.dart'; // <-- Add this import
import 'storage_pagination.dart';

class FolderFile {
  final String name;
  final bool isFolder;
  final String bucket;
  final String fullPath;
  FolderFile({
    required this.name,
    required this.isFolder,
    required this.bucket,
    required this.fullPath,
  });
}

class _FolderCacheEntry {
  final List<FolderFile> items;
  final DateTime fetchedAt;

  const _FolderCacheEntry(this.items, this.fetchedAt);
}

class _FolderListingRequest {
  final int epoch;
  final Future<List<FolderFile>> future;

  const _FolderListingRequest(this.epoch, this.future);
}

typedef StorageFolderListOverride =
    Future<List<FileObject>> Function(String bucket, String folderPath);

class PastPaperProvider extends ChangeNotifier {
  PastPaperProvider({StorageFolderListOverride? folderListOverride})
    : _folderListOverride = folderListOverride;

  final StorageFolderListOverride? _folderListOverride;
  List<FolderFile> _items = [];
  bool _loading = false;
  String? _error;

  static const Duration _cacheTtl = Duration(minutes: 2);
  final Map<String, Map<String, _FolderCacheEntry>> _cache = {};
  final Map<String, _FolderListingRequest> _inFlightListings = {};
  final Map<String, int> _folderEpochs = {};
  int _loadRequestId = 0;

  Map<String, Map<String, List<FolderFile>>> get cache => {
    for (final bucketEntry in _cache.entries)
      bucketEntry.key: {
        for (final folderEntry in bucketEntry.value.entries)
          folderEntry.key: folderEntry.value.items,
      },
  };

  List<FolderFile> get items => _items;
  bool get loading => _loading;
  String? get error => _error;

  String _currentBucket = 'pastpapers';
  String _currentPath = '';

  String get currentBucket => _currentBucket;
  String get currentPath => _currentPath;

  Future<List<FolderFile>> getFolderListing(
    String bucket,
    String folderPath, {
    bool force = false,
  }) async {
    _pruneExpiredCache();
    final normalizedBucket = bucket.isEmpty ? 'pastpapers' : bucket;
    final cached = _cache[normalizedBucket]?[folderPath];
    if (!force &&
        cached != null &&
        DateTime.now().difference(cached.fetchedAt) < _cacheTtl) {
      return cached.items;
    }

    final key = _listingKey(normalizedBucket, folderPath);
    final epoch = _folderEpochs[key] ?? 0;
    final existingRequest = _inFlightListings[key];
    if (existingRequest != null && existingRequest.epoch == epoch) {
      return existingRequest.future;
    }

    final request = _FolderListingRequest(
      epoch,
      _fetchFolder(normalizedBucket, folderPath),
    );
    _inFlightListings[key] = request;
    try {
      final items = await request.future;
      final immutableItems = List<FolderFile>.unmodifiable(items);
      if ((_folderEpochs[key] ?? 0) == epoch &&
          identical(_inFlightListings[key], request)) {
        _cache.putIfAbsent(normalizedBucket, () => {})[folderPath] =
            _FolderCacheEntry(immutableItems, DateTime.now());
      }
      return immutableItems;
    } finally {
      if (identical(_inFlightListings[key], request)) {
        _inFlightListings.remove(key);
      }
    }
  }

  void _pruneExpiredCache() {
    final now = DateTime.now();
    for (final bucketCache in _cache.values) {
      bucketCache.removeWhere(
        (_, entry) => now.difference(entry.fetchedAt) >= _cacheTtl,
      );
    }
  }

  void invalidateFolder(
    String bucket,
    String folderPath, {
    bool includeDescendants = false,
  }) {
    final normalizedBucket = bucket.isEmpty ? 'pastpapers' : bucket;
    final bucketCache = _cache[normalizedBucket];
    final paths = <String>{folderPath};
    if (includeDescendants) {
      final prefix = folderPath.isEmpty ? '' : '$folderPath/';
      paths.addAll(
        _knownListingPaths(
          normalizedBucket,
        ).where((path) => path != folderPath && path.startsWith(prefix)),
      );
    }
    for (final path in paths) {
      bucketCache?.remove(path);
      final key = _listingKey(normalizedBucket, path);
      _folderEpochs[key] = (_folderEpochs[key] ?? 0) + 1;
    }
  }

  Set<String> _knownListingPaths(String bucket) {
    final paths = <String>{
      ...?_cache[bucket]?.keys,
      for (final key in _folderEpochs.keys)
        if (key.startsWith('$bucket\u0000')) key.substring(bucket.length + 1),
      for (final key in _inFlightListings.keys)
        if (key.startsWith('$bucket\u0000')) key.substring(bucket.length + 1),
    };
    return paths;
  }

  String _listingKey(String bucket, String path) => '$bucket\u0000$path';

  void invalidateStoragePath(
    String bucket,
    String objectPath, {
    bool isFolder = false,
  }) {
    final separator = objectPath.lastIndexOf('/');
    final parentPath = separator < 0 ? '' : objectPath.substring(0, separator);
    invalidateFolder(bucket, parentPath);
    if (isFolder) {
      invalidateFolder(bucket, objectPath, includeDescendants: true);
    }
  }

  Future<void> prefetchAll() async {
    try {
      await _prefetchBucketDepth('pastpapers', maxDepth: 1);
    } catch (e, stack) {
      debugPrint('[ERROR] Prefetch exception: $e');
      debugPrint('[ERROR] Stack trace: $stack');
    }
  }

  Future<void> _prefetchBucketDepth(
    String bucketName, {
    int maxDepth = 1,
  }) async {
    await _recursivePrefetchDepth(bucketName, '', 0, maxDepth);
    debugPrint(
      '[DEBUG] Finished prefetch for bucket "$bucketName". Folder count: ${_cache[bucketName]?.length}',
    );
  }

  Future<void> _recursivePrefetchDepth(
    String bucket,
    String folderPath,
    int currentDepth,
    int maxDepth,
  ) async {
    debugPrint(
      '[DEBUG] Fetching folder: bucket="$bucket", path="$folderPath", depth=$currentDepth',
    );
    final items = await getFolderListing(bucket, folderPath);
    debugPrint(
      '[DEBUG] Folder "$folderPath" in bucket "$bucket" has ${items.length} items.',
    );
    if (currentDepth < maxDepth) {
      for (final item in items.where((f) => f.isFolder)) {
        await _recursivePrefetchDepth(
          bucket,
          item.fullPath,
          currentDepth + 1,
          maxDepth,
        );
      }
    }
  }

  Future<List<FolderFile>> _fetchFolder(
    String bucket,
    String folderPath,
  ) async {
    final response = await _listStorageFolder(bucket, folderPath);
    final List<FolderFile> items = [];
    for (final item in response) {
      final rawName = item.name;
      if (rawName == '.keep' || rawName == '.emptyFolderPlaceholder') continue;
      bool isFolder = false;
      String displayName = rawName;
      if (rawName.endsWith('_folder')) {
        isFolder = true;
        displayName = rawName.substring(0, rawName.length - '_folder'.length);
      } else {
        // If item has no metadata or has a mime type, treat as file
        isFolder = item.metadata == null && !rawName.contains('.');
      }
      final fullPath = folderPath.isEmpty ? rawName : '$folderPath/$rawName';
      items.add(
        FolderFile(
          name: displayName,
          isFolder: isFolder,
          bucket: bucket,
          fullPath: fullPath,
        ),
      );
    }
    // No filtering: both folders and files are included
    return items;
  }

  Future<List<FileObject>> _listStorageFolder(
    String bucket,
    String folderPath, {
    SupabaseClient? client,
  }) {
    final override = _folderListOverride;
    if (override != null) return override(bucket, folderPath);

    return listAllStorageItems(
      client ?? Supabase.instance.client,
      bucket,
      folderPath,
    );
  }

  // Only show real folders/files at root
  List<FolderFile>? getFolderItems(String folderPath, String? bucket) {
    final usedBucket = (bucket == null || bucket.isEmpty)
        ? 'pastpapers'
        : bucket;
    return _cache[usedBucket]?[folderPath]?.items;
  }

  Future<void> fetchRootFoldersAndFiles({
    String? bucket,
    bool force = false,
  }) async {
    await loadFolder(bucket ?? 'pastpapers', '', force: force);
  }

  Future<void> fetchFolderContents(
    String? bucket,
    String folderPath, {
    bool force = false,
  }) async {
    await loadFolder(bucket ?? 'pastpapers', folderPath, force: force);
  }

  Future<void> loadFolder(
    String bucket,
    String folderPath, {
    bool force = false,
  }) async {
    final usedBucket = bucket.isEmpty ? 'pastpapers' : bucket;
    final requestId = ++_loadRequestId;
    final changedLocation =
        _currentBucket != usedBucket || _currentPath != folderPath;
    _currentBucket = usedBucket;
    _currentPath = folderPath;
    _loading = true;
    _error = null;
    if (changedLocation) _items = [];
    notifyListeners();

    try {
      final items = await getFolderListing(
        usedBucket,
        folderPath,
        force: force,
      );
      if (requestId != _loadRequestId) return;
      _items = items;
    } catch (e) {
      if (requestId != _loadRequestId) return;
      _error = 'Failed to fetch "$folderPath" from "$usedBucket": $e';
      _items = [];
    } finally {
      if (requestId == _loadRequestId) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  // Add this method for clearing items safely
  void clearItems() {
    _items = [];
    notifyListeners();
  }

  /// Search all files/folders in all buckets/paths by name (case-insensitive, recursive, real-time)
  Future<List<FolderFile>> searchAllRealtime(String query) async {
    if (query.trim().isEmpty) return [];
    final lowerQuery = query.trim().toLowerCase();
    final List<FolderFile> results = [];
    await _searchFolderRecursive(
      'pastpapers',
      '',
      lowerQuery,
      results,
      <String>{},
      () => true,
    );
    return results;
  }

  Future<void> searchAllRealtimeStream(
    String query,
    StreamController<FolderFile> controller, {
    bool Function()? isCurrent,
  }) async {
    if (query.trim().isEmpty) {
      controller.close();
      return;
    }
    final lowerQuery = query.trim().toLowerCase();
    final isActive = isCurrent ?? () => !controller.isClosed;
    try {
      await _searchFolderRecursiveStream(
        'pastpapers',
        '',
        lowerQuery,
        controller,
        <String>{},
        <String>{},
        isActive,
      );
    } finally {
      if (!controller.isClosed) await controller.close();
    }
  }

  Future<void> _searchFolderRecursive(
    String bucket,
    String folderPath,
    String lowerQuery,
    List<FolderFile> results,
    Set<String> visited,
    bool Function() isCurrent,
  ) async {
    if (!isCurrent() || !visited.add(folderPath)) return;
    final response = await getFolderListing(bucket, folderPath);
    if (!isCurrent()) return;
    for (final item in response) {
      if (!isCurrent()) return;
      if (item.name.toLowerCase().contains(lowerQuery)) results.add(item);
      if (item.isFolder) {
        await _searchFolderRecursive(
          bucket,
          item.fullPath,
          lowerQuery,
          results,
          visited,
          isCurrent,
        );
      }
    }
  }

  Future<void> _searchFolderRecursiveStream(
    String bucket,
    String folderPath,
    String lowerQuery,
    StreamController<FolderFile> controller,
    Set<String> visited,
    Set<String> emittedPaths,
    bool Function() isCurrent,
  ) async {
    if (!isCurrent() || controller.isClosed || !visited.add(folderPath)) return;
    final response = await getFolderListing(bucket, folderPath);
    if (!isCurrent() || controller.isClosed) return;
    for (final item in response) {
      if (!isCurrent() || controller.isClosed) return;
      if (item.name.toLowerCase().contains(lowerQuery) &&
          emittedPaths.add(item.fullPath)) {
        controller.add(item);
      }
      if (item.isFolder) {
        await _searchFolderRecursiveStream(
          bucket,
          item.fullPath,
          lowerQuery,
          controller,
          visited,
          emittedPaths,
          isCurrent,
        );
      }
    }
  }
}

// Fetch folder contents and update provider
void fetchFolder({
  required BuildContext context,
  required String folderPath,
  String? bucket,
  bool force = false,
}) {
  final provider = Provider.of<PastPaperProvider>(context, listen: false);
  final usedBucket = (bucket == null || bucket.isEmpty) ? 'pastpapers' : bucket;
  provider.loadFolder(usedBucket, folderPath, force: force);
}

// Helper to count files/folders inside a folder (excluding .keep and .emptyFolderPlaceholder)
Future<int> getFolderItemCount(BuildContext context, FolderFile folder) async {
  final provider = Provider.of<PastPaperProvider>(context, listen: false);
  final items = await provider.getFolderListing(folder.bucket, folder.fullPath);
  return items.length;
}

Future<List<FileObject>> listAllStorageItems(
  SupabaseClient client,
  String bucket,
  String folderPath,
) {
  return fetchAllStoragePages<FileObject>(
    bucket: bucket,
    path: folderPath,
    fetchPage: (offset, limit) => client.storage
        .from(bucket)
        .list(
          path: folderPath,
          searchOptions: SearchOptions(
            limit: limit,
            offset: offset,
            sortBy: const SortBy(column: 'name', order: 'asc'),
          ),
        ),
    itemKey: (item) => item.name,
  );
}

// Download logic
Future<void> downloadFile(BuildContext context, FolderFile file) async {
  final client = Supabase.instance.client;
  final url = client.storage.from(file.bucket).getPublicUrl(file.fullPath);
  final filename = file.name;
  final savePath = '/storage/emulated/0/Download/$filename';

  showModalBottomSheet(
    context: context,
    isDismissible: false,
    builder: (context) {
      double progress = 0.0;
      return StatefulBuilder(
        builder: (context, setState) {
          Future.microtask(() async {
            try {
              final response = await client.storage
                  .from(file.bucket)
                  .download(file.fullPath);
              final fileOut = File(savePath);
              await fileOut.writeAsBytes(response);
              setState(() {
                progress = 1.0;
              });
            } catch (e) {
              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Download failed: $e'),
                  backgroundColor: appError,
                ),
              );
            }
          });

          return Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Downloading...',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                LinearProgressIndicator(value: progress),
                const SizedBox(height: 16),
                Text('${(progress * 100).toStringAsFixed(0)}%'),
                const SizedBox(height: 16),
                Text(
                  'Saving to: $savePath',
                  style: const TextStyle(fontSize: 13, color: appTextMuted),
                ),
                if (progress == 1.0)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Done'),
                    ),
                  ),
              ],
            ),
          );
        },
      );
    },
  );
}

// Helper to build file URL using correct SupabaseClient and bucket
String buildFileUrl(String bucket, String filePath) {
  final client = Supabase.instance.client;
  return client.storage.from(bucket).getPublicUrl(filePath);
}

// File upload logic
Future<void> showUploadFileDialog({
  required BuildContext context,
  required String folderPath,
  required String bucket,
  required VoidCallback onUploaded,
}) async {
  final result = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      backgroundColor: Colors.white,
      title: const Text(
        'Select File Type',
        style: TextStyle(fontWeight: FontWeight.w700, color: appPrimary),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ElevatedButton.icon(
            icon: const Icon(Icons.image, color: Colors.white),
            label: const Text('Image'),
            style: ElevatedButton.styleFrom(
              backgroundColor: appPrimary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              minimumSize: const Size.fromHeight(44),
            ),
            onPressed: () => Navigator.pop(ctx, 'image'),
          ),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            icon: const Icon(Icons.picture_as_pdf, color: Colors.white),
            label: const Text('PDF'),
            style: ElevatedButton.styleFrom(
              backgroundColor: appPrimary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              minimumSize: const Size.fromHeight(44),
            ),
            onPressed: () => Navigator.pop(ctx, 'pdf'),
          ),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            icon: const Icon(Icons.insert_drive_file, color: Colors.white),
            label: const Text('Other File'),
            style: ElevatedButton.styleFrom(
              backgroundColor: appPrimary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              minimumSize: const Size.fromHeight(44),
            ),
            onPressed: () => Navigator.pop(ctx, 'other'),
          ),
        ],
      ),
    ),
  );
  if (result == 'image') {
    await _showImageSourceDialog(context, folderPath, bucket, onUploaded);
  } else if (result == 'pdf') {
    await _pickAndUploadPDF(context, folderPath, bucket, onUploaded);
  } else if (result == 'other') {
    await _pickAndUploadAny(context, folderPath, bucket, onUploaded);
  }
}

Future<void> _showImageSourceDialog(
  BuildContext context,
  String folderPath,
  String bucket,
  VoidCallback onUploaded,
) async {
  final source = await showDialog<ImageSource>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      backgroundColor: Colors.white,
      title: const Text(
        'Select Image Source',
        style: TextStyle(fontWeight: FontWeight.w700, color: appPrimary),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ElevatedButton.icon(
            icon: const Icon(Icons.camera_alt, color: Colors.white),
            label: const Text('Camera'),
            style: ElevatedButton.styleFrom(
              backgroundColor: appPrimary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              minimumSize: const Size.fromHeight(44),
            ),
            onPressed: () => Navigator.pop(ctx, ImageSource.camera),
          ),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            icon: const Icon(Icons.photo_library, color: Colors.white),
            label: const Text('Gallery'),
            style: ElevatedButton.styleFrom(
              backgroundColor: appPrimary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              minimumSize: const Size.fromHeight(44),
            ),
            onPressed: () => Navigator.pop(ctx, ImageSource.gallery),
          ),
        ],
      ),
    ),
  );
  if (source != null) {
    await _pickAndUploadImage(context, source, folderPath, bucket, onUploaded);
  }
}

// Prompt user for a new file name (returns null if cancelled)
Future<String?> promptForFileName(
  BuildContext context,
  String originalName,
) async {
  // Use path package to split extension safely
  final ext = p.extension(originalName);
  final baseName = ext.isNotEmpty
      ? originalName.substring(0, originalName.length - ext.length)
      : originalName;
  final controller = TextEditingController(text: baseName);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      backgroundColor: Colors.white,
      title: const Text(
        'Rename File',
        style: TextStyle(fontWeight: FontWeight.w700, color: appPrimary),
      ),
      content: TextField(
        controller: controller,
        decoration: InputDecoration(
          labelText: 'File name',
          suffixText: ext,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
        autofocus: true,
      ),
      actionsPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.pop(ctx, null),
          style: OutlinedButton.styleFrom(
            foregroundColor: appPrimary,
            side: const BorderSide(color: appBorder),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () {
            final name = controller.text.trim();
            if (name.isEmpty) return;
            Navigator.pop(ctx, '$name$ext');
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: appPrimary,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}

// Prompt user for a new folder name (returns null if cancelled)
Future<String?> promptForFolderName(BuildContext context) async {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      backgroundColor: Colors.white,
      title: const Text(
        'Create Folder',
        style: TextStyle(fontWeight: FontWeight.w700, color: appPrimary),
      ),
      content: TextField(
        controller: controller,
        decoration: InputDecoration(
          labelText: 'Folder name',
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
        autofocus: true,
      ),
      actionsPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.pop(ctx, null),
          style: OutlinedButton.styleFrom(
            foregroundColor: appPrimary,
            side: const BorderSide(color: appBorder),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () {
            final name = controller.text.trim();
            if (name.isEmpty) return;
            Navigator.pop(ctx, name);
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: appPrimary,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: const Text('Create'),
        ),
      ],
    ),
  );
}

// Create folder in Supabase storage (adds _folder suffix)
Future<void> createFolder({
  required BuildContext context,
  required String folderPath,
  required String bucket,
  required VoidCallback onCreated,
}) async {
  final folderName = await promptForFolderName(context);
  if (folderName == null || folderName.trim().isEmpty) return;

  final folderObjectName = '${folderName}_folder';
  final fullPath = folderPath.isEmpty
      ? folderObjectName
      : '$folderPath/$folderObjectName';

  // Use correct client for temp bucket
  final client = Supabase.instance.client;

  try {
    // Create a temporary empty file to represent the folder
    final tempDir = Directory.systemTemp;
    final tempFile = await File(
      '${tempDir.path}/empty_folder_placeholder',
    ).create();
    await tempFile.writeAsBytes([]);
    await client.storage
        .from(bucket)
        .upload(
          fullPath,
          tempFile,
          fileOptions: const FileOptions(
            upsert: false,
            contentType: 'application/x-empty',
          ),
        );
    invalidateStorageListing(context, bucket, fullPath, isFolder: true);
    await tempFile.delete();
    // --- Add edit log ---
    await logEditEvent(
      'Created folder "$folderName" at "$fullPath" in bucket "$bucket"',
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Folder "$folderName" created!'),
        backgroundColor: appSuccess,
      ),
    );
    onCreated();
    refreshCurrentFolder(context);
  } catch (e) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Failed to create folder: ${e.toString().replaceAll('Exception: ', '')}',
        ),
        backgroundColor: appError,
      ),
    );
  }
}

// Helper to refresh current folder after upload/deletion
void refreshCurrentFolder(BuildContext context) {
  final provider = Provider.of<PastPaperProvider>(context, listen: false);
  if (provider.currentPath.isEmpty) {
    provider.fetchRootFoldersAndFiles(force: true);
  } else {
    provider.fetchFolderContents(
      provider.currentBucket,
      provider.currentPath,
      force: true,
    );
  }
}

void invalidateStorageListing(
  BuildContext context,
  String bucket,
  String objectPath, {
  bool isFolder = false,
}) {
  Provider.of<PastPaperProvider>(
    context,
    listen: false,
  ).invalidateStoragePath(bucket, objectPath, isFolder: isFolder);
}

Future<void> _pickAndUploadImage(
  BuildContext context,
  ImageSource source,
  String folderPath,
  String bucket,
  VoidCallback onUploaded,
) async {
  final picker = ImagePicker();
  final picked = await picker.pickImage(source: source);
  if (picked == null) return;

  // Ask for new file name
  final newName = await promptForFileName(context, picked.name);
  if (newName == null || newName.trim().isEmpty) return;

  final file = File(picked.path);
  final storagePath = folderPath.isEmpty ? newName : '$folderPath/$newName';

  // Show upload progress as a persistent SnackBar
  final scaffold = ScaffoldMessenger.of(context);
  final progressController = ValueNotifier<double>(0.0);
  final uploadingSnackBar = SnackBar(
    duration: const Duration(days: 1),
    content: ValueListenableBuilder<double>(
      valueListenable: progressController,
      builder: (context, progress, _) {
        return Row(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                progress < 1.0 ? 'Uploading...' : 'Image uploaded!',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        );
      },
    ),
    behavior: SnackBarBehavior.floating,
    backgroundColor: appPrimary,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    margin: const EdgeInsets.all(16),
  );
  scaffold.showSnackBar(uploadingSnackBar);

  try {
    final client = Supabase.instance.client;

    await client.storage
        .from(bucket)
        .upload(
          storagePath,
          file,
          fileOptions: const FileOptions(upsert: true),
        );
    invalidateStorageListing(context, bucket, storagePath);
    // --- Add edit log ---
    await logEditEvent(
      'Uploaded image "$newName" to "$storagePath" in bucket "$bucket"',
    );
    progressController.value = 1.0;
    await Future.delayed(const Duration(milliseconds: 700));
    scaffold.hideCurrentSnackBar();
    scaffold.showSnackBar(
      const SnackBar(
        content: Text('Image uploaded!'),
        backgroundColor: appSuccess,
        duration: Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(14)),
        ),
        margin: EdgeInsets.all(16),
      ),
    );
    onUploaded();
    refreshCurrentFolder(context);
  } catch (e) {
    scaffold.hideCurrentSnackBar();
    scaffold.showSnackBar(
      SnackBar(
        content: Text(
          e.toString().contains('SocketException') ||
                  e.toString().toLowerCase().contains('network') ||
                  e.toString().toLowerCase().contains('connection')
              ? 'Network error: Please check your internet connection and try again.'
              : 'Upload failed: ${e.toString().replaceAll('Exception: ', '')}',
        ),
        backgroundColor: appError,
        duration: const Duration(seconds: 3),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(14)),
        ),
        margin: const EdgeInsets.all(16),
      ),
    );
  }
}

Future<void> _pickAndUploadPDF(
  BuildContext context,
  String folderPath,
  String bucket,
  VoidCallback onUploaded,
) async {
  final result = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: ['pdf'],
  );
  if (result == null || result.files.isEmpty) return;

  // Ask for new file name
  final newName = await promptForFileName(context, result.files.single.name);
  if (newName == null || newName.trim().isEmpty) return;

  final file = File(result.files.single.path!);
  final storagePath = folderPath.isEmpty ? newName : '$folderPath/$newName';

  // Show upload progress as a persistent SnackBar
  final scaffold = ScaffoldMessenger.of(context);
  final progressController = ValueNotifier<double>(0.0);
  final uploadingSnackBar = SnackBar(
    duration: const Duration(days: 1),
    content: ValueListenableBuilder<double>(
      valueListenable: progressController,
      builder: (context, progress, _) {
        return Row(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                progress < 1.0 ? 'Uploading...' : 'PDF uploaded!',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        );
      },
    ),
    behavior: SnackBarBehavior.floating,
    backgroundColor: appPrimary,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    margin: const EdgeInsets.all(16),
  );
  scaffold.showSnackBar(uploadingSnackBar);

  try {
    final client = Supabase.instance.client;

    await client.storage
        .from(bucket)
        .upload(
          storagePath,
          file,
          fileOptions: const FileOptions(upsert: true),
        );
    invalidateStorageListing(context, bucket, storagePath);
    // --- Add edit log ---
    await logEditEvent(
      'Uploaded PDF "$newName" to "$storagePath" in bucket "$bucket"',
    );
    progressController.value = 1.0;
    await Future.delayed(const Duration(milliseconds: 700));
    scaffold.hideCurrentSnackBar();
    scaffold.showSnackBar(
      const SnackBar(
        content: Text('PDF uploaded!'),
        backgroundColor: appSuccess,
        duration: Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(14)),
        ),
        margin: EdgeInsets.all(16),
      ),
    );
    onUploaded();
    refreshCurrentFolder(context);
  } catch (e) {
    scaffold.hideCurrentSnackBar();
    scaffold.showSnackBar(
      SnackBar(
        content: Text(
          e.toString().contains('SocketException') ||
                  e.toString().toLowerCase().contains('network') ||
                  e.toString().toLowerCase().contains('connection')
              ? 'Network error: Please check your internet connection and try again.'
              : 'Upload failed: ${e.toString().replaceAll('Exception: ', '')}',
        ),
        backgroundColor: appError,
        duration: const Duration(seconds: 3),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(14)),
        ),
        margin: const EdgeInsets.all(16),
      ),
    );
  }
}

// Add this function for any file type
Future<void> _pickAndUploadAny(
  BuildContext context,
  String folderPath,
  String bucket,
  VoidCallback onUploaded,
) async {
  final result = await FilePicker.platform.pickFiles(type: FileType.any);
  if (result == null || result.files.isEmpty) return;

  final newName = await promptForFileName(context, result.files.single.name);
  if (newName == null || newName.trim().isEmpty) return;

  final file = File(result.files.single.path!);
  final storagePath = folderPath.isEmpty ? newName : '$folderPath/$newName';

  final scaffold = ScaffoldMessenger.of(context);
  final progressController = ValueNotifier<double>(0.0);
  final uploadingSnackBar = SnackBar(
    duration: const Duration(days: 1),
    content: ValueListenableBuilder<double>(
      valueListenable: progressController,
      builder: (context, progress, _) {
        return Row(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                progress < 1.0 ? 'Uploading...' : 'File uploaded!',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        );
      },
    ),
    behavior: SnackBarBehavior.floating,
    backgroundColor: appPrimary,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    margin: const EdgeInsets.all(16),
  );
  scaffold.showSnackBar(uploadingSnackBar);

  try {
    final client = Supabase.instance.client;

    await client.storage
        .from(bucket)
        .upload(
          storagePath,
          file,
          fileOptions: const FileOptions(upsert: true),
        );
    invalidateStorageListing(context, bucket, storagePath);
    // --- Add edit log ---
    await logEditEvent(
      'Uploaded file "$newName" to "$storagePath" in bucket "$bucket"',
    );
    progressController.value = 1.0;
    await Future.delayed(const Duration(milliseconds: 700));
    scaffold.hideCurrentSnackBar();
    scaffold.showSnackBar(
      const SnackBar(
        content: Text('File uploaded!'),
        backgroundColor: appSuccess,
        duration: Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(14)),
        ),
        margin: EdgeInsets.all(16),
      ),
    );
    onUploaded();
    refreshCurrentFolder(context);
  } catch (e) {
    scaffold.hideCurrentSnackBar();
    scaffold.showSnackBar(
      SnackBar(
        content: Text(
          e.toString().contains('SocketException') ||
                  e.toString().toLowerCase().contains('network') ||
                  e.toString().toLowerCase().contains('connection')
              ? 'Network error: Please check your internet connection and try again.'
              : 'Upload failed: ${e.toString().replaceAll('Exception: ', '')}',
        ),
        backgroundColor: appError,
        duration: const Duration(seconds: 3),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(14)),
        ),
        margin: const EdgeInsets.all(16),
      ),
    );
  }
}

// Rename file or folder in Supabase storage
Future<bool> renameItem({
  required BuildContext context,
  required FolderFile item,
  required String newName,
}) async {
  final bucket = item.bucket;
  final client = Supabase.instance.client;
  final parentPath = item.fullPath.contains('/')
      ? item.fullPath.substring(0, item.fullPath.lastIndexOf('/'))
      : '';
  final newFullPath = parentPath.isEmpty ? newName : '$parentPath/$newName';

  try {
    if (item.isFolder) {
      // Recursively copy all contents to new folder path
      await _copyFolderRecursive(client, bucket, item.fullPath, newFullPath);

      // Create empty folder marker for new folder
      final tempDir = Directory.systemTemp;
      final tempFile = await File(
        '${tempDir.path}/empty_folder_placeholder',
      ).create();
      await tempFile.writeAsBytes([]);
      await client.storage
          .from(bucket)
          .upload(
            newFullPath,
            tempFile,
            fileOptions: const FileOptions(
              upsert: false,
              contentType: 'application/x-empty',
            ),
          );
      await tempFile.delete();

      // Recursively delete old folder and its contents
      await _deleteFolderRecursive(client, bucket, item.fullPath);

      // --- Add edit log ---
      await logEditEvent(
        'Renamed folder "${item.fullPath}" to "$newFullPath" in bucket "$bucket"',
      );
    } else {
      // File: copy to new full path, delete old
      final fileBytes = await client.storage
          .from(bucket)
          .download(item.fullPath);
      // Use a temp file for upload
      final tempDir = Directory.systemTemp;
      final tempFile = await File('${tempDir.path}/temp_rename_file').create();
      await tempFile.writeAsBytes(fileBytes);
      await client.storage
          .from(bucket)
          .upload(
            newFullPath,
            tempFile,
            fileOptions: const FileOptions(upsert: true),
          );
      await tempFile.delete();
      await client.storage.from(bucket).remove([item.fullPath]);
      // --- Add edit log ---
      await logEditEvent(
        'Renamed file "${item.fullPath}" to "$newFullPath" in bucket "$bucket"',
      );
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Renamed successfully!'),
        backgroundColor: appSuccess,
      ),
    );
    invalidateStorageListing(
      context,
      bucket,
      item.fullPath,
      isFolder: item.isFolder,
    );
    invalidateStorageListing(
      context,
      bucket,
      newFullPath,
      isFolder: item.isFolder,
    );
    refreshCurrentFolder(context);
    return true;
  } catch (e) {
    invalidateStorageListing(
      context,
      bucket,
      item.fullPath,
      isFolder: item.isFolder,
    );
    invalidateStorageListing(
      context,
      bucket,
      newFullPath,
      isFolder: item.isFolder,
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Rename failed: ${e.toString()}'),
        backgroundColor: appError,
      ),
    );
    return false;
  }
}

// Helper: recursively copy all files/folders from oldPath to newPath
Future<void> _copyFolderRecursive(
  SupabaseClient client,
  String bucket,
  String oldPath,
  String newPath,
) async {
  final items = await listAllStorageItems(client, bucket, oldPath);
  for (final item in items) {
    final oldItemPath = '$oldPath/${item.name}';
    final newItemPath = '$newPath/${item.name}';
    final isFolder = item.name.endsWith('_folder');
    if (isFolder) {
      // Recursively copy subfolder
      await _copyFolderRecursive(client, bucket, oldItemPath, newItemPath);
      // Create empty folder marker for subfolder
      final tempDir = Directory.systemTemp;
      final tempFile = await File(
        '${tempDir.path}/empty_folder_placeholder',
      ).create();
      await tempFile.writeAsBytes([]);
      await client.storage
          .from(bucket)
          .upload(
            newItemPath,
            tempFile,
            fileOptions: const FileOptions(
              upsert: false,
              contentType: 'application/x-empty',
            ),
          );
      await tempFile.delete();
    } else {
      // Copy file
      final fileBytes = await client.storage.from(bucket).download(oldItemPath);
      await client.storage
          .from(bucket)
          .upload(
            newItemPath,
            File.fromRawPath(fileBytes),
            fileOptions: const FileOptions(upsert: true),
          );
    }
  }
}

// Helper: recursively delete all files/folders under a folder
Future<void> _deleteFolderRecursive(
  SupabaseClient client,
  String bucket,
  String folderPath,
) async {
  final items = await listAllStorageItems(client, bucket, folderPath);
  for (final item in items) {
    final itemPath = '$folderPath/${item.name}';
    final isFolder = item.name.endsWith('_folder');
    if (isFolder) {
      await _deleteFolderRecursive(client, bucket, itemPath);
      await client.storage.from(bucket).remove([itemPath]);
    } else {
      await client.storage.from(bucket).remove([itemPath]);
    }
  }
  await client.storage.from(bucket).remove([folderPath]);
  // --- Add edit log ---
  await logEditEvent('Deleted folder "$folderPath" in bucket "$bucket"');
}
