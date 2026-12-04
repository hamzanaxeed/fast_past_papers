import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'getfiles.dart';
import 'other_Viewers.dart';
import 'main.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'dart:io';
import 'feedback.dart';
import 'log.dart'; // <-- Add this import
import 'message_File.dart';
import 'options_Screen.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'authentications.dart';
import 'view_Logs.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'dart:async';
import 'editor_Handling.dart';
import 'package:fast_past_papers/contact_Us.dart';
import 'app_theme.dart';

class PastPaperHomeScreen extends StatefulWidget {
  const PastPaperHomeScreen({Key? key}) : super(key: key);

  @override
  State<PastPaperHomeScreen> createState() => _PastPaperHomeScreenState();
}

class _PastPaperHomeScreenState extends State<PastPaperHomeScreen> {
  final ValueNotifier<String> _folderPath = ValueNotifier<String>('');
  final ValueNotifier<String?> _bucket = ValueNotifier<String?>('pastpapers');
  final ValueNotifier<String> _title = ValueNotifier<String>('Past Papers');
  final List<_FolderNavState> _navStack = [
    _FolderNavState('', 'Past Papers', 'pastpapers'),
  ];

  // --- Search state ---
  final TextEditingController _searchController = TextEditingController();
  bool _isSearching = false;
  bool _isSearchLoading = false;
  String? _searchError;
  List<FolderFile> _searchResults = [];
  StreamController<FolderFile>? _searchStreamController;
  final Set<String> _searchResultPaths = {};
  Timer? _searchDebounce;
  int _searchGeneration = 0;
  late final Future<bool> _canEditFuture;
  late final Future<bool> _isAdminFuture;

  // Selection mode state
  bool _selectionMode = false;
  Set<String> _selectedItems = {};

  @override
  void initState() {
    super.initState();
    _canEditFuture = _canEdit();
    _isAdminFuture = _isAdmin();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        fetchFolder(context: context, folderPath: '', bucket: 'pastpapers');
      }
    });
  }

  Future<bool> _isAdmin() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.email == null) return false;
    final response = await Supabase.instance.client
        .from('Admins')
        .select('admin_Email')
        .eq('admin_Email', user.email!.toLowerCase())
        .maybeSingle();
    return response != null;
  }

  Future<bool> _canUpload() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.isAnonymous) return false;
    // Allow any logged-in user to upload files
    return true;
  }

  Future<bool> _canCreateFolder() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.email == null) return false;
    final email = user.email!.toLowerCase();
    final admin = await Supabase.instance.client
        .from('Admins')
        .select('admin_Email')
        .eq('admin_Email', email)
        .maybeSingle();
    if (admin != null) return true;
    final editor = await Supabase.instance.client
        .from('Editors')
        .select('Editor_Email')
        .eq('Editor_Email', email)
        .maybeSingle();
    return editor != null;
  }

  Future<bool> _canEdit() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.email == null) return false;
    final email = user.email!.toLowerCase();
    final admin = await Supabase.instance.client
        .from('Admins')
        .select('admin_Email')
        .eq('admin_Email', email)
        .maybeSingle();
    if (admin != null) return true;
    final editor = await Supabase.instance.client
        .from('Editors')
        .select('Editor_Email')
        .eq('Editor_Email', email)
        .maybeSingle();
    return editor != null;
  }

  void _handleMenu(
    BuildContext context,
    String value,
    bool canCreateFolder,
    bool isAdmin,
  ) async {
    if (value == 'editors') {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const EditorHandlingScreen()),
      );
      return;
    }
    if (value == 'feedback') {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null || user.isAnonymous) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Only loged in users can send feedback'),
            backgroundColor: appError,
          ),
        );
        return;
      }
      if (isAdmin) {
        showAdminFeedbackScreen(context);
      } else {
        showFeedbackDialog(context);
      }
    } else if (value == 'log' && isAdmin) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const ViewLogsScreen()),
      );
    } else if (value == 'message' && isAdmin) {
      showManageMessagesDialog(context);
    } else if (value == 'upload_file') {
      final canUpload = await _canUpload();
      if (!canUpload) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Only logged-in user can upload files.'),
            backgroundColor: appError,
          ),
        );
        return;
      }
      showUploadFileDialog(
        context: context,
        folderPath: _folderPath.value,
        bucket: _bucket.value ?? 'pastpapers',
        onUploaded: () {
          if (mounted) {
            setState(() {});
            _refreshSearchIfActive();
          }
        },
      );
    } else if (value == 'create_folder' && canCreateFolder) {
      await createFolder(
        context: context,
        folderPath: _folderPath.value,
        bucket: _bucket.value ?? 'pastpapers',
        onCreated: () {
          if (mounted) {
            setState(() {});
            _refreshSearchIfActive();
          }
        },
      );
    } else if (value == 'logout') {
      await FirebaseAuth.instance.signOut();
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const EmailAuthScreen()),
        (route) => false,
      );
    }
  }

  void _navigateToFolder(String folderPath, String title, String? bucket) {
    final usedBucket = bucket ?? 'pastpapers';
    _navStack
      ..clear()
      ..add(_FolderNavState('', 'Past Papers', usedBucket));
    var parentPath = '';
    final segments = folderPath.split('/').where((part) => part.isNotEmpty);
    for (final segment in segments) {
      parentPath = parentPath.isEmpty ? segment : '$parentPath/$segment';
      final segmentTitle = segment.endsWith('_folder')
          ? segment.substring(0, segment.length - '_folder'.length)
          : segment;
      _navStack.add(
        _FolderNavState(
          parentPath,
          parentPath == folderPath ? title : segmentTitle,
          usedBucket,
        ),
      );
    }
    _folderPath.value = folderPath;
    _title.value = folderPath.isEmpty ? 'Past Papers' : title;
    _bucket.value = usedBucket;
    fetchFolder(context: context, folderPath: folderPath, bucket: usedBucket);
  }

  Future<bool> _onWillPop() async {
    if (_navStack.length > 1) {
      _navStack.removeLast();
      final prev = _navStack.last;
      _folderPath.value = prev.folderPath;
      _title.value = prev.title;
      _bucket.value = prev.bucket;
      // Fetch previous folder contents
      fetchFolder(
        context: context,
        folderPath: prev.folderPath,
        bucket: prev.bucket,
      );
      return false;
    }
    return true;
  }

  void _performSearch(String query) {
    _searchDebounce?.cancel();
    final generation = ++_searchGeneration;
    final oldController = _searchStreamController;
    _searchStreamController = null;
    if (oldController != null) unawaited(oldController.close());

    final normalizedQuery = query.trim().toLowerCase();
    if (normalizedQuery.isEmpty) {
      setState(() {
        _isSearching = false;
        _isSearchLoading = false;
        _searchError = null;
        _searchResults = [];
        _searchResultPaths.clear();
      });
      return;
    }

    setState(() {
      _isSearching = true;
      _isSearchLoading = true;
      _searchError = null;
      _searchResults = [];
      _searchResultPaths.clear();
    });

    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      _startSearch(normalizedQuery, generation);
    });
  }

  void _startSearch(String query, int generation) {
    if (!mounted || generation != _searchGeneration) return;
    final provider = Provider.of<PastPaperProvider>(context, listen: false);
    final controller = StreamController<FolderFile>();
    setState(() {
      _searchStreamController = controller;
    });
    provider
        .searchAllRealtimeStream(
          query,
          controller,
          isCurrent: () => mounted && generation == _searchGeneration,
        )
        .then((_) {
          if (mounted && generation == _searchGeneration) {
            setState(() {
              _isSearchLoading = false;
            });
          }
        })
        .catchError((Object error) {
          if (!controller.isClosed) unawaited(controller.close());
          if (mounted && generation == _searchGeneration) {
            setState(() {
              _isSearchLoading = false;
              _searchError = 'Search failed: $error';
              _searchResults = [];
              _searchResultPaths.clear();
            });
          }
        });
  }

  void _retrySearch() => _performSearch(_searchController.text);

  void _clearSearch() {
    _searchDebounce?.cancel();
    _searchGeneration++;
    final controller = _searchStreamController;
    _searchStreamController = null;
    if (controller != null) unawaited(controller.close());
    _searchController.clear();
    setState(() {
      _isSearching = false;
      _isSearchLoading = false;
      _searchError = null;
      _searchResults = [];
      _searchResultPaths.clear();
    });
  }

  String _parentFolderLabel(String fullPath) {
    final segments = fullPath.split('/');
    if (segments.length < 2) return 'Past Papers';
    segments.removeLast();
    return segments
        .map(
          (segment) => segment.endsWith('_folder')
              ? segment.substring(0, segment.length - '_folder'.length)
              : segment,
        )
        .join(' / ');
  }

  void _refreshSearchIfActive() {
    if (_isSearching && _searchController.text.trim().isNotEmpty) {
      _performSearch(_searchController.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _canEditFuture,
      builder: (context, snapshot) {
        final canEdit = snapshot.data ?? false;
        return FutureBuilder<bool>(
          future: _isAdminFuture,
          builder: (context, adminSnapshot) {
            final isAdmin = adminSnapshot.data ?? false;
            return ValueListenableBuilder<String>(
              valueListenable: _folderPath,
              builder: (context, folderPath, _) {
                return PopScope(
                  canPop: !_selectionMode && folderPath.isEmpty,
                  onPopInvokedWithResult: (didPop, result) {
                    if (didPop) return;
                    if (_selectionMode) {
                      setState(() {
                        _selectionMode = false;
                        _selectedItems.clear();
                      });
                    } else if (_navStack.length > 1) {
                      _onWillPop();
                    }
                  },
                  child: Scaffold(
                    appBar: AppBar(
                      title: ValueListenableBuilder<String>(
                        valueListenable: _title,
                        builder: (context, title, _) => Text(
                          title,
                          style: Theme.of(context).textTheme.titleLarge,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      leading: IconButton(
                        icon: Icon(
                          (_navStack.length == 1)
                              ? Icons.arrow_back
                              : Icons.arrow_back_ios,
                        ),
                        onPressed: () async {
                          if (_selectionMode) {
                            setState(() {
                              _selectionMode = false;
                              _selectedItems.clear();
                            });
                          } else if (_navStack.length == 1) {
                            Navigator.of(context).pop();
                          } else {
                            await _onWillPop();
                          }
                        },
                      ),
                      actions: [
                        if (!_selectionMode)
                          PopupMenuButton<String>(
                            icon: const Icon(Icons.more_vert),
                            color: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            onSelected: (value) {
                              if (value == 'about_us') {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const ContactUsScreen(),
                                  ),
                                );
                              } else {
                                _handleMenu(context, value, canEdit, isAdmin);
                              }
                            },
                            itemBuilder: (context) => [
                              if (isAdmin)
                                PopupMenuItem(
                                  value: 'editors',
                                  child: Row(
                                    children: const [
                                      Icon(
                                        Icons.manage_accounts,
                                        color: appPrimary,
                                      ),
                                      SizedBox(width: 10),
                                      Text('Manage Editors'),
                                    ],
                                  ),
                                ),
                              PopupMenuItem(
                                value: 'feedback',
                                child: Row(
                                  children: const [
                                    Icon(
                                      Icons.feedback_outlined,
                                      color: appPrimary,
                                    ),
                                    SizedBox(width: 10),
                                    Text('Feedback'),
                                  ],
                                ),
                              ),
                              if (isAdmin)
                                PopupMenuItem(
                                  value: 'log',
                                  child: Row(
                                    children: const [
                                      Icon(Icons.list_alt, color: appPrimary),
                                      SizedBox(width: 10),
                                      Text('View Logs'),
                                    ],
                                  ),
                                ),
                              if (isAdmin)
                                PopupMenuItem(
                                  value: 'message',
                                  child: Row(
                                    children: const [
                                      Icon(Icons.message, color: appPrimary),
                                      SizedBox(width: 10),
                                      Text('Manage Messages'),
                                    ],
                                  ),
                                ),
                              if (_folderPath.value.isNotEmpty)
                                PopupMenuItem(
                                  value: 'upload_file',
                                  child: Row(
                                    children: const [
                                      Icon(
                                        Icons.upload_file,
                                        color: appPrimary,
                                      ),
                                      SizedBox(width: 10),
                                      Text('Upload File'),
                                    ],
                                  ),
                                ),
                              if (canEdit && _folderPath.value.isNotEmpty)
                                PopupMenuItem(
                                  value: 'create_folder',
                                  child: Row(
                                    children: const [
                                      Icon(
                                        Icons.create_new_folder,
                                        color: appPrimary,
                                      ),
                                      SizedBox(width: 10),
                                      Text('Create Folder'),
                                    ],
                                  ),
                                ),
                              PopupMenuItem(
                                value: 'logout',
                                child: Row(
                                  children: const [
                                    Icon(Icons.logout, color: appPrimary),
                                    SizedBox(width: 10),
                                    Text('Logout'),
                                  ],
                                ),
                              ),
                              PopupMenuItem(
                                value: 'about_us',
                                child: Row(
                                  children: const [
                                    Icon(Icons.contact_mail, color: appPrimary),
                                    SizedBox(width: 10),
                                    Text('About Us'),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        if (_selectionMode)
                          IconButton(
                            icon: const Icon(Icons.delete),
                            color: Theme.of(context).colorScheme.error,
                            tooltip: 'Delete Selected',
                            onPressed: _selectedItems.isEmpty
                                ? null
                                : () async {
                                    final provider =
                                        Provider.of<PastPaperProvider>(
                                          context,
                                          listen: false,
                                        );
                                    final items =
                                        (_isSearching
                                                ? _searchResults
                                                : provider.items)
                                            .where(
                                              (item) => _selectedItems.contains(
                                                item.fullPath,
                                              ),
                                            )
                                            .toList();
                                    final confirm = await showDialog<bool>(
                                      context: context,
                                      builder: (ctx2) => AlertDialog(
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            18,
                                          ),
                                        ),
                                        backgroundColor: Colors.white,
                                        title: Row(
                                          children: const [
                                            Icon(
                                              Icons.delete,
                                              color: appError,
                                              size: 28,
                                            ),
                                            SizedBox(width: 10),
                                            Text(
                                              'Delete Selected',
                                              style: TextStyle(
                                                color: appPrimary,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ],
                                        ),
                                        content: Text(
                                          'Are you sure you want to delete ${items.length} selected item(s)?',
                                          style: const TextStyle(
                                            fontSize: 16,
                                            color: appTextPrimary,
                                          ),
                                        ),
                                        actionsPadding:
                                            const EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 8,
                                            ),
                                        actions: [
                                          OutlinedButton(
                                            onPressed: () =>
                                                Navigator.pop(ctx2, false),
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor: appPrimary,
                                              side: const BorderSide(
                                                color: appPrimary,
                                              ),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                              ),
                                            ),
                                            child: const Text('Cancel'),
                                          ),
                                          ElevatedButton(
                                            onPressed: () =>
                                                Navigator.pop(ctx2, true),
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: appError,
                                              foregroundColor: Colors.white,
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                              ),
                                            ),
                                            child: const Text('Delete'),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (confirm == true) {
                                      final client = Supabase.instance.client;
                                      var deletedCount = 0;
                                      Object? firstError;
                                      for (final item in items) {
                                        try {
                                          if (item.isFolder) {
                                            await _deleteFolderRecursive(
                                              client,
                                              item.bucket,
                                              item.fullPath,
                                            );
                                            // --- Add edit log ---
                                            await logEditEvent(
                                              'Deleted folder "${item.fullPath}" in bucket "${item.bucket}"',
                                            );
                                          } else {
                                            await client.storage
                                                .from(item.bucket)
                                                .remove([item.fullPath]);
                                            // --- Add edit log ---
                                            await logEditEvent(
                                              'Deleted file "${item.fullPath}" in bucket "${item.bucket}"',
                                            );
                                          }
                                          invalidateStorageListing(
                                            context,
                                            item.bucket,
                                            item.fullPath,
                                            isFolder: item.isFolder,
                                          );
                                          deletedCount++;
                                        } catch (error) {
                                          invalidateStorageListing(
                                            context,
                                            item.bucket,
                                            item.fullPath,
                                            isFolder: item.isFolder,
                                          );
                                          firstError ??= error;
                                        }
                                      }
                                      final failedCount =
                                          items.length - deletedCount;
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            failedCount == 0
                                                ? 'Deleted $deletedCount item(s)!'
                                                : 'Deleted $deletedCount item(s); failed to delete $failedCount. $firstError',
                                          ),
                                          backgroundColor: failedCount == 0
                                              ? appSuccess
                                              : appError,
                                        ),
                                      );
                                      setState(() {
                                        _selectionMode = false;
                                        _selectedItems.clear();
                                      });
                                      refreshCurrentFolder(context);
                                      _refreshSearchIfActive();
                                    }
                                  },
                          ),
                      ],
                    ),
                    body: SafeArea(
                      child: Column(
                        children: [
                          // --- Search bar UI ---
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                            child: TextField(
                              controller: _searchController,
                              decoration: InputDecoration(
                                hintText: 'Search files or folders...',
                                prefixIcon: const Icon(Icons.search),
                                suffixIcon: _isSearching
                                    ? IconButton(
                                        icon: const Icon(Icons.clear),
                                        onPressed: _clearSearch,
                                      )
                                    : null,
                              ),
                              style: TextStyle(
                                fontSize: 16,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                              onChanged: _performSearch,
                            ),
                          ),
                          // --- Search results or normal folder view ---
                          Expanded(
                            child: _isSearching
                                ? _buildSearchResults()
                                : _buildFolderContentsAsTiles(),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  // --- Widget to show folder contents as tiles (like timetable) ---
  Widget _buildFolderContentsAsTiles() {
    return ValueListenableBuilder<String>(
      valueListenable: _folderPath,
      builder: (context, folderPath, _) {
        return ValueListenableBuilder<String?>(
          valueListenable: _bucket,
          builder: (context, bucket, _) {
            final provider = Provider.of<PastPaperProvider>(
              context,
              listen: true,
            );
            final items = provider.items;
            if (provider.loading) {
              return const Center(child: CircularProgressIndicator());
            }
            if (provider.error != null) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        provider.error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: () => fetchFolder(
                          context: context,
                          folderPath: folderPath,
                          bucket: bucket,
                          force: true,
                        ),
                        icon: const Icon(Icons.refresh),
                        label: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              );
            }
            if (items.isEmpty) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.folder_open,
                      color: Theme.of(
                        context,
                      ).colorScheme.primary.withOpacity(0.55),
                      size: 56,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'This folder is empty.',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w500,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              );
            }
            return FutureBuilder<bool>(
              future: _canEditFuture,
              builder: (context, adminSnapshot) {
                final canEdit = adminSnapshot.data ?? false;
                return ListView.builder(
                  padding: const EdgeInsets.symmetric(
                    vertical: 16,
                    horizontal: 12,
                  ),
                  itemCount: items.length,
                  itemBuilder: (context, idx) {
                    final item = items[idx];
                    final isFolder = item.isFolder;
                    final selected = _selectedItems.contains(item.fullPath);
                    return GestureDetector(
                      onLongPress:
                          canEdit // <-- Allow both admin/editor
                          ? () async {
                              if (_selectionMode) return;
                              showModalBottomSheet(
                                context: context,
                                shape: const RoundedRectangleBorder(
                                  borderRadius: BorderRadius.vertical(
                                    top: Radius.circular(18),
                                  ),
                                ),
                                builder: (ctx) {
                                  return SafeArea(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        ListTile(
                                          leading: const Icon(
                                            Icons.select_all,
                                            color: appPrimary,
                                          ),
                                          title: const Text('Select More'),
                                          onTap: () {
                                            Navigator.pop(ctx);
                                            setState(() {
                                              _selectionMode = true;
                                              _selectedItems = {item.fullPath};
                                            });
                                          },
                                        ),
                                        ListTile(
                                          leading: const Icon(
                                            Icons.delete,
                                            color: appError,
                                          ),
                                          title: const Text('Delete'),
                                          onTap: () async {
                                            Navigator.pop(ctx);
                                            final confirm = await showDialog<bool>(
                                              context: context,
                                              builder: (ctx2) => AlertDialog(
                                                shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(18),
                                                ),
                                                backgroundColor: Colors.white,
                                                title: Row(
                                                  children: const [
                                                    Icon(
                                                      Icons.delete,
                                                      color: appError,
                                                      size: 28,
                                                    ),
                                                    SizedBox(width: 10),
                                                    Text(
                                                      'Delete',
                                                      style: TextStyle(
                                                        color: appPrimary,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                content: Text(
                                                  'Are you sure you want to delete "${item.name}"?',
                                                  style: const TextStyle(
                                                    fontSize: 16,
                                                    color: appTextPrimary,
                                                  ),
                                                ),
                                                actionsPadding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 12,
                                                      vertical: 8,
                                                    ),
                                                actions: [
                                                  OutlinedButton(
                                                    onPressed: () =>
                                                        Navigator.pop(
                                                          ctx2,
                                                          false,
                                                        ),
                                                    style: OutlinedButton.styleFrom(
                                                      foregroundColor:
                                                          appPrimary,
                                                      side: const BorderSide(
                                                        color: appPrimary,
                                                      ),
                                                      shape: RoundedRectangleBorder(
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              12,
                                                            ),
                                                      ),
                                                    ),
                                                    child: const Text('Cancel'),
                                                  ),
                                                  ElevatedButton(
                                                    onPressed: () =>
                                                        Navigator.pop(
                                                          ctx2,
                                                          true,
                                                        ),
                                                    style: ElevatedButton.styleFrom(
                                                      backgroundColor: appError,
                                                      foregroundColor:
                                                          Colors.white,
                                                      shape: RoundedRectangleBorder(
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              12,
                                                            ),
                                                      ),
                                                    ),
                                                    child: const Text('Delete'),
                                                  ),
                                                ],
                                              ),
                                            );
                                            if (confirm == true) {
                                              try {
                                                final client =
                                                    Supabase.instance.client;
                                                if (isFolder) {
                                                  await _deleteFolderRecursively(
                                                    item.fullPath,
                                                    item.bucket,
                                                  );
                                                  // --- Add edit log ---
                                                  await logEditEvent(
                                                    'Deleted folder "${item.fullPath}" in bucket "${item.bucket}"',
                                                  );
                                                } else {
                                                  await client.storage
                                                      .from(item.bucket)
                                                      .remove([item.fullPath]);
                                                  // --- Add edit log ---
                                                  await logEditEvent(
                                                    'Deleted file "${item.fullPath}" in bucket "${item.bucket}"',
                                                  );
                                                }
                                                invalidateStorageListing(
                                                  context,
                                                  item.bucket,
                                                  item.fullPath,
                                                  isFolder: item.isFolder,
                                                );
                                                ScaffoldMessenger.of(
                                                  context,
                                                ).showSnackBar(
                                                  SnackBar(
                                                    content: Text(
                                                      'Deleted "${item.name}"',
                                                    ),
                                                    backgroundColor: appSuccess,
                                                  ),
                                                );
                                                setState(() {});
                                                refreshCurrentFolder(context);
                                              } catch (e) {
                                                invalidateStorageListing(
                                                  context,
                                                  item.bucket,
                                                  item.fullPath,
                                                  isFolder: item.isFolder,
                                                );
                                                ScaffoldMessenger.of(
                                                  context,
                                                ).showSnackBar(
                                                  SnackBar(
                                                    content: Text(
                                                      'Delete failed: $e',
                                                    ),
                                                    backgroundColor: appError,
                                                  ),
                                                );
                                              }
                                            }
                                          },
                                        ),
                                        ListTile(
                                          leading: const Icon(
                                            Icons.drive_file_rename_outline,
                                            color: appPrimary,
                                          ),
                                          title: const Text('Rename'),
                                          onTap: () async {
                                            Navigator.pop(ctx);
                                            await _showRenameDialog(item);
                                          },
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              );
                            }
                          : null,
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 10),
                        decoration: _cardDecoration(
                          color: isFolder ? appPrimary.withOpacity(0.08) : null,
                          selected: selected,
                        ),
                        child: Material(
                          color: Colors.transparent,
                          borderRadius: BorderRadius.circular(16),
                          clipBehavior: Clip.antiAlias,
                          child: ListTile(
                            leading: Container(
                              decoration: BoxDecoration(
                                color: appPrimary.withOpacity(0.1),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              padding: const EdgeInsets.all(6),
                              child: Icon(
                                isFolder
                                    ? Icons.folder
                                    : Icons.insert_drive_file,
                                color: appPrimary,
                                size: isFolder ? 28 : 24,
                              ),
                            ),
                            title: Text(
                              item.name,
                              style: TextStyle(
                                fontSize: 16,
                                color: Theme.of(context).colorScheme.onSurface,
                                letterSpacing: 0.2,
                              ),
                              softWrap: true,
                              maxLines: null,
                            ),
                            onTap: _selectionMode
                                ? () {
                                    setState(() {
                                      if (_selectedItems.contains(
                                        item.fullPath,
                                      )) {
                                        _selectedItems.remove(item.fullPath);
                                      } else {
                                        _selectedItems.add(item.fullPath);
                                      }
                                    });
                                  }
                                : (isFolder
                                      ? () => _navigateToFolder(
                                          item.fullPath,
                                          item.name,
                                          item.bucket,
                                        )
                                      : () {
                                          final fileUrl = buildFileUrl(
                                            item.bucket,
                                            item.fullPath,
                                          );
                                          Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder: (_) => OtherViewer(
                                                url: fileUrl,
                                                name: item.name,
                                              ),
                                            ),
                                          );
                                        }),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (isFolder)
                                  FutureBuilder<int>(
                                    future: getFolderItemCount(context, item),
                                    builder: (context, snapshot) {
                                      if (snapshot.hasError) {
                                        return Tooltip(
                                          message:
                                              'Could not load folder count. Tap to retry. ${snapshot.error}',
                                          child: IconButton(
                                            onPressed: () => setState(() {}),
                                            icon: const Icon(Icons.refresh),
                                            color: Theme.of(
                                              context,
                                            ).colorScheme.error,
                                          ),
                                        );
                                      }
                                      if (!snapshot.hasData) {
                                        return const SizedBox(
                                          width: 28,
                                          height: 22,
                                          child: Center(
                                            child: SizedBox(
                                              width: 14,
                                              height: 14,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                              ),
                                            ),
                                          ),
                                        );
                                      }
                                      return Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: appPrimary,
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                          boxShadow: [
                                            BoxShadow(
                                              color: Colors.black.withOpacity(
                                                0.08,
                                              ),
                                              blurRadius: 4,
                                              offset: const Offset(0, 2),
                                            ),
                                          ],
                                        ),
                                        child: Text(
                                          '${snapshot.data}',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 16,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                // Add download button for files (same position as folder count)
                                if (!isFolder)
                                  Material(
                                    color: Colors.transparent,
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(24),
                                      onTap: () => downloadFile(context, item),
                                      child: Tooltip(
                                        message: 'Download',
                                        child: Container(
                                          padding: const EdgeInsets.all(8),
                                          decoration: BoxDecoration(
                                            color: appSuccess.withOpacity(0.15),
                                            borderRadius: BorderRadius.circular(
                                              24,
                                            ),
                                          ),
                                          child: const Icon(
                                            Icons.download_for_offline_rounded,
                                            color: appSuccess,
                                            size: 28,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                if (_selectionMode)
                                  Checkbox(
                                    value: selected,
                                    onChanged: (val) {
                                      setState(() {
                                        if (val == true) {
                                          _selectedItems.add(item.fullPath);
                                        } else {
                                          _selectedItems.remove(item.fullPath);
                                        }
                                      });
                                    },
                                  ),
                              ],
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            hoverColor: appPrimary.withOpacity(0.07),
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  // --- Widget to show search results ---
  Widget _buildSearchResults() {
    if (_searchError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _searchError!,
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _retrySearch,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry search'),
              ),
            ],
          ),
        ),
      );
    }
    if (_searchStreamController == null) {
      return _isSearchLoading
          ? const Center(child: CircularProgressIndicator())
          : const SizedBox.shrink();
    }
    return StreamBuilder<FolderFile>(
      stream: _searchStreamController!.stream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            _searchResults.isEmpty) {
          return const Center(child: CircularProgressIndicator());
        }
        // Only add new unique results
        if (snapshot.hasData) {
          final item = snapshot.data!;
          if (_searchResultPaths.add(item.fullPath)) {
            _searchResults.add(item);
          }
        }
        if (_searchResults.isEmpty && !_isSearchLoading) {
          return Center(
            child: Text(
              'No results found.',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w500,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          );
        }

        return FutureBuilder<bool>(
          future: _canEditFuture,
          builder: (context, adminSnapshot) {
            final canEdit = adminSnapshot.data ?? false;
            return ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
              itemCount: _searchResults.length,
              itemBuilder: (context, idx) {
                final item = _searchResults[idx];
                final isFolder = item.isFolder;
                final selected = _selectedItems.contains(item.fullPath);
                return GestureDetector(
                  onLongPress: canEdit
                      ? () async {
                          if (_selectionMode) return;
                          showModalBottomSheet(
                            context: context,
                            shape: const RoundedRectangleBorder(
                              borderRadius: BorderRadius.vertical(
                                top: Radius.circular(18),
                              ),
                            ),
                            builder: (ctx) {
                              return SafeArea(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    ListTile(
                                      leading: const Icon(
                                        Icons.select_all,
                                        color: appPrimary,
                                      ),
                                      title: const Text('Select More'),
                                      onTap: () {
                                        Navigator.pop(ctx);
                                        setState(() {
                                          _selectionMode = true;
                                          _selectedItems = {item.fullPath};
                                        });
                                      },
                                    ),
                                    ListTile(
                                      leading: const Icon(
                                        Icons.delete,
                                        color: appError,
                                      ),
                                      title: const Text('Delete'),
                                      onTap: () async {
                                        Navigator.pop(ctx);
                                        final confirm = await showDialog<bool>(
                                          context: context,
                                          builder: (ctx2) => AlertDialog(
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(18),
                                            ),
                                            backgroundColor: Colors.white,
                                            title: Row(
                                              children: const [
                                                Icon(
                                                  Icons.delete,
                                                  color: appError,
                                                  size: 28,
                                                ),
                                                SizedBox(width: 10),
                                                Text(
                                                  'Delete',
                                                  style: TextStyle(
                                                    color: appPrimary,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                              ],
                                            ),
                                            content: Text(
                                              'Are you sure you want to delete "${item.name}"?',
                                              style: const TextStyle(
                                                fontSize: 16,
                                                color: appTextPrimary,
                                              ),
                                            ),
                                            actionsPadding:
                                                const EdgeInsets.symmetric(
                                                  horizontal: 12,
                                                  vertical: 8,
                                                ),
                                            actions: [
                                              OutlinedButton(
                                                onPressed: () =>
                                                    Navigator.pop(ctx2, false),
                                                style: OutlinedButton.styleFrom(
                                                  foregroundColor: appPrimary,
                                                  side: const BorderSide(
                                                    color: appPrimary,
                                                  ),
                                                  shape: RoundedRectangleBorder(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          12,
                                                        ),
                                                  ),
                                                ),
                                                child: const Text('Cancel'),
                                              ),
                                              ElevatedButton(
                                                onPressed: () =>
                                                    Navigator.pop(ctx2, true),
                                                style: ElevatedButton.styleFrom(
                                                  backgroundColor: appError,
                                                  foregroundColor: Colors.white,
                                                  shape: RoundedRectangleBorder(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          12,
                                                        ),
                                                  ),
                                                ),
                                                child: const Text('Delete'),
                                              ),
                                            ],
                                          ),
                                        );
                                        if (confirm == true) {
                                          try {
                                            final client =
                                                Supabase.instance.client;
                                            if (isFolder) {
                                              await _deleteFolderRecursively(
                                                item.fullPath,
                                                item.bucket,
                                              );
                                              // --- Add edit log ---
                                              await logEditEvent(
                                                'Deleted folder "${item.fullPath}" in bucket "${item.bucket}"',
                                              );
                                            } else {
                                              await client.storage
                                                  .from(item.bucket)
                                                  .remove([item.fullPath]);
                                              // --- Add edit log ---
                                              await logEditEvent(
                                                'Deleted file "${item.fullPath}" in bucket "${item.bucket}"',
                                              );
                                            }
                                            invalidateStorageListing(
                                              context,
                                              item.bucket,
                                              item.fullPath,
                                              isFolder: item.isFolder,
                                            );
                                            ScaffoldMessenger.of(
                                              context,
                                            ).showSnackBar(
                                              SnackBar(
                                                content: Text(
                                                  'Deleted "${item.name}"',
                                                ),
                                                backgroundColor: appSuccess,
                                              ),
                                            );
                                            _refreshSearchIfActive();
                                          } catch (e) {
                                            invalidateStorageListing(
                                              context,
                                              item.bucket,
                                              item.fullPath,
                                              isFolder: item.isFolder,
                                            );
                                            _refreshSearchIfActive();
                                            ScaffoldMessenger.of(
                                              context,
                                            ).showSnackBar(
                                              SnackBar(
                                                content: Text(
                                                  'Delete failed: $e',
                                                ),
                                                backgroundColor: appError,
                                              ),
                                            );
                                          }
                                        }
                                      },
                                    ),
                                    ListTile(
                                      leading: const Icon(
                                        Icons.drive_file_rename_outline,
                                        color: appPrimary,
                                      ),
                                      title: const Text('Rename'),
                                      onTap: () async {
                                        Navigator.pop(ctx);
                                        await _showRenameDialog(item);
                                      },
                                    ),
                                  ],
                                ),
                              );
                            },
                          );
                        }
                      : null,
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 10),
                    decoration: _cardDecoration(
                      color: isFolder ? appPrimary.withOpacity(0.08) : null,
                      selected: selected,
                    ),
                    child: Material(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(16),
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        leading: Container(
                          decoration: BoxDecoration(
                            color: appPrimary.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          padding: const EdgeInsets.all(6),
                          child: Icon(
                            isFolder ? Icons.folder : Icons.insert_drive_file,
                            color: appPrimary,
                            size: isFolder ? 28 : 24,
                          ),
                        ),
                        title: Text(
                          item.name,
                          style: TextStyle(
                            fontSize: 16,
                            color: Theme.of(context).colorScheme.onSurface,
                            letterSpacing: 0.2,
                          ),
                          softWrap: true,
                          maxLines: null,
                        ),
                        subtitle: Text(
                          _parentFolderLabel(item.fullPath),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                        onTap: _selectionMode
                            ? () {
                                setState(() {
                                  if (_selectedItems.contains(item.fullPath)) {
                                    _selectedItems.remove(item.fullPath);
                                  } else {
                                    _selectedItems.add(item.fullPath);
                                  }
                                });
                              }
                            : (isFolder
                                  ? () {
                                      _clearSearch();
                                      _navigateToFolder(
                                        item.fullPath,
                                        item.name,
                                        item.bucket,
                                      );
                                    }
                                  : () {
                                      final fileUrl = buildFileUrl(
                                        item.bucket,
                                        item.fullPath,
                                      );
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => OtherViewer(
                                            url: fileUrl,
                                            name: item.name,
                                          ),
                                        ),
                                      );
                                    }),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (isFolder)
                              FutureBuilder<int>(
                                future: getFolderItemCount(context, item),
                                builder: (context, snapshot) {
                                  if (snapshot.hasError) {
                                    return Tooltip(
                                      message:
                                          'Could not load folder count. Tap to retry. ${snapshot.error}',
                                      child: IconButton(
                                        onPressed: () => setState(() {}),
                                        icon: const Icon(Icons.refresh),
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.error,
                                      ),
                                    );
                                  }
                                  if (!snapshot.hasData) {
                                    return const SizedBox(
                                      width: 28,
                                      height: 22,
                                      child: Center(
                                        child: SizedBox(
                                          width: 14,
                                          height: 14,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        ),
                                      ),
                                    );
                                  }
                                  return Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: appPrimary,
                                      borderRadius: BorderRadius.circular(10),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withOpacity(0.08),
                                          blurRadius: 4,
                                          offset: const Offset(0, 2),
                                        ),
                                      ],
                                    ),
                                    child: Text(
                                      '${snapshot.data}',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            // Add download button for files (same position as folder count)
                            if (!isFolder)
                              Material(
                                color: Colors.transparent,
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(24),
                                  onTap: () => downloadFile(context, item),
                                  child: Tooltip(
                                    message: 'Download',
                                    child: Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: appSuccess.withOpacity(0.15),
                                        borderRadius: BorderRadius.circular(24),
                                      ),
                                      child: const Icon(
                                        Icons.download_for_offline_rounded,
                                        color: appSuccess,
                                        size: 28,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            if (_selectionMode)
                              Checkbox(
                                value: selected,
                                onChanged: (val) {
                                  setState(() {
                                    if (val == true) {
                                      _selectedItems.add(item.fullPath);
                                    } else {
                                      _selectedItems.remove(item.fullPath);
                                    }
                                  });
                                },
                              ),
                          ],
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        hoverColor: appPrimary.withOpacity(0.07),
                      ),
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  // --- Replace the rename dialog and logic with the provided version ---
  Future<void> _showRenameDialog(FolderFile file) async {
    final isFolder = file.isFolder;
    final oldName = isFolder ? file.name.replaceAll('_folder', '') : file.name;
    final controller = TextEditingController(text: oldName);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Rename ${isFolder ? "Folder" : "File"}'),
        content: TextField(
          controller: controller,
          decoration: InputDecoration(
            hintText: isFolder ? 'Folder name' : 'File name',
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context, controller.text.trim());
            },
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    if (result != null && result.isNotEmpty && result != oldName) {
      await _renameItem(file, result, isFolder: isFolder);
    }
  }

  Future<void> _renameItem(
    FolderFile file,
    String newName, {
    required bool isFolder,
  }) async {
    final oldPath = file.fullPath;
    final parentPath = oldPath.contains('/')
        ? oldPath.substring(0, oldPath.lastIndexOf('/'))
        : '';
    final targetName = isFolder && !newName.endsWith('_folder')
        ? '${newName}_folder'
        : newName;
    final newPath = parentPath.isEmpty ? targetName : '$parentPath/$targetName';
    setState(() {
      // Optionally show loading indicator
    });
    try {
      if (isFolder) {
        await _moveFolderRecursively(oldPath, newPath, file.bucket);
        // --- Add edit log ---
        await logEditEvent(
          'Renamed folder "$oldPath" to "$newPath" in bucket "${file.bucket}"',
        );
      } else {
        await Supabase.instance.client.storage
            .from(file.bucket)
            .move(oldPath, newPath);
        // --- Add edit log ---
        await logEditEvent(
          'Renamed file "$oldPath" to "$newPath" in bucket "${file.bucket}"',
        );
      }
      invalidateStorageListing(
        context,
        file.bucket,
        oldPath,
        isFolder: isFolder,
      );
      invalidateStorageListing(
        context,
        file.bucket,
        newPath,
        isFolder: isFolder,
      );
      refreshCurrentFolder(context);
      _refreshSearchIfActive();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Renamed successfully!'),
          backgroundColor: appSuccess,
        ),
      );
    } catch (e) {
      invalidateStorageListing(
        context,
        file.bucket,
        oldPath,
        isFolder: isFolder,
      );
      invalidateStorageListing(
        context,
        file.bucket,
        newPath,
        isFolder: isFolder,
      );
      _refreshSearchIfActive();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to rename: $e'),
          backgroundColor: appError,
        ),
      );
    }
  }

  Future<void> _moveFolderRecursively(
    String oldPath,
    String newPath,
    String bucket,
  ) async {
    final contents = await listAllStorageItems(
      Supabase.instance.client,
      bucket,
      oldPath,
    );
    for (final item in contents) {
      final oldItemPath = '$oldPath/${item.name}';
      final newItemPath = '$newPath/${item.name}';
      if (item.name.endsWith('_folder')) {
        await _moveFolderRecursively(oldItemPath, newItemPath, bucket);
      } else {
        await Supabase.instance.client.storage
            .from(bucket)
            .move(oldItemPath, newItemPath);
      }
    }
    // Optionally, remove the old folder's .keep file if present
    try {
      await Supabase.instance.client.storage.from(bucket).remove([
        '$oldPath/.keep',
      ]);
    } catch (_) {}
  }

  // --- Replace the recursive delete logic for folders ---
  Future<void> _deleteFolderRecursively(
    String folderPath,
    String bucket,
  ) async {
    final contents = await listAllStorageItems(
      Supabase.instance.client,
      bucket,
      folderPath,
    );
    for (final item in contents) {
      final itemPath = '$folderPath/${item.name}';
      if (item.name.endsWith('_folder')) {
        await _deleteFolderRecursively(itemPath, bucket);
        // Delete the subfolder marker itself
        await Supabase.instance.client.storage.from(bucket).remove([itemPath]);
      } else {
        await Supabase.instance.client.storage.from(bucket).remove([itemPath]);
      }
    }
    // Remove the folder marker itself
    await Supabase.instance.client.storage.from(bucket).remove([folderPath]);
    // Optionally, remove the .keep file if present
    final keepPath = '$folderPath/.keep';
    try {
      await Supabase.instance.client.storage.from(bucket).remove([keepPath]);
    } catch (_) {}
  }

  // Add this helper for recursive folder deletion (matching the signature used in the code)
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
    // Remove the folder marker itself
    await client.storage.from(bucket).remove([folderPath]);
    // --- Add edit log ---
    await logEditEvent('Deleted folder "$folderPath" in bucket "$bucket"');
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchGeneration++;
    final controller = _searchStreamController;
    if (controller != null) unawaited(controller.close());
    _searchController.dispose();
    _folderPath.dispose();
    _bucket.dispose();
    _title.dispose();
    super.dispose();
  }

  // Add this method to match navigation UI card style
  BoxDecoration _cardDecoration({Color? color, bool selected = false}) =>
      BoxDecoration(
        color: selected ? appPrimary.withOpacity(0.1) : (color ?? Colors.white),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: selected ? appPrimary.withOpacity(0.45) : appBorder,
        ),
      );
}

// Helper class for navigation stack
class _FolderNavState {
  final String folderPath;
  final String title;
  final String? bucket;
  _FolderNavState(this.folderPath, this.title, this.bucket);
}
