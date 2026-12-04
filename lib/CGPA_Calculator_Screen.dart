import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'feedback.dart';
import 'message_File.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as supa;
import 'options_Screen.dart';
import 'authentications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'contact_Us.dart';
import 'app_theme.dart';

class CgpaCalculatorScreen extends StatefulWidget {
  const CgpaCalculatorScreen({Key? key}) : super(key: key);

  @override
  State<CgpaCalculatorScreen> createState() => _CgpaCalculatorScreenState();
}

class _CgpaCalculatorScreenState extends State<CgpaCalculatorScreen>
    with SingleTickerProviderStateMixin {
  final List<Semester> _semesters = [Semester(gpa: '')];
  final List<TextEditingController> _controllers = [TextEditingController()];
  double? cgpa;
  late AnimationController _controller;
  late Animation<double> _fadeAnimation;

  @override
  void initState() {
    _controller = AnimationController(
      duration: const Duration(milliseconds: 700),
      vsync: this,
    );
    _fadeAnimation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeInOut,
    );
    _loadSavedSemesters();
    super.initState();
  }

  Future<void> _loadSavedSemesters() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList('cgpa_semesters');
    setState(() {
      _semesters.clear();
      _controllers.clear();
      if (saved != null && saved.isNotEmpty) {
        for (var gpa in saved) {
          _semesters.add(Semester(gpa: gpa));
          _controllers.add(TextEditingController(text: gpa));
        }
      } else {
        _semesters.add(Semester(gpa: ''));
        _controllers.add(TextEditingController());
      }
    });
  }

  Future<void> _saveSemesters() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      'cgpa_semesters',
      _semesters.map((s) => s.gpa).toList(),
    );
  }

  void _addSemester() {
    setState(() {
      _semesters.add(Semester(gpa: ''));
      _controllers.add(TextEditingController());
    });
    _saveSemesters();
  }

  void _removeSemester(int index) {
    if (_semesters.length > 1) {
      setState(() {
        _semesters.removeAt(index);
        _controllers.removeAt(index);
      });
      _saveSemesters();
    }
  }

  void _calculateCGPA() async {
    double totalGpa = 0;
    int count = 0;
    bool hasError = false;

    for (int i = 0; i < _semesters.length; i++) {
      final value = _controllers[i].text;
      final gpa = double.tryParse(value);
      if (gpa == null || gpa < 0 || gpa > 4) {
        hasError = true;
        break;
      }
      _semesters[i].gpa = value;
      totalGpa += gpa;
      count++;
    }

    if (hasError || count == 0) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Please enter valid GPA values (0.0 - 4.0) for all semesters.',
            ),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      setState(() {
        cgpa = null;
      });
      return;
    }

    setState(() {
      cgpa = totalGpa / count;
      _controller.forward(from: 0);
    });
    await _saveSemesters();
  }

  int get totalSemesters => _semesters.length;

  Widget _buildSemesterTile(int index) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
        child: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: appPrimary.withOpacity(0.1),
              child: Text(
                '${index + 1}',
                style: const TextStyle(
                  color: appPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextFormField(
                controller: _controllers[index],
                decoration: const InputDecoration(
                  labelText: 'GPA',
                  helperText: 'Enter a value from 0.0 to 4.0',
                  isDense: true,
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                autovalidateMode: AutovalidateMode.onUserInteraction,
                onChanged: (value) {
                  if (value.startsWith('-')) return;
                  _semesters[index].gpa = value;
                  _saveSemesters();
                },
                validator: (value) {
                  if (value == null || value.isEmpty) return null;
                  final numVal = double.tryParse(value);
                  if (numVal == null) return 'Enter a valid number';
                  if (numVal < 0) return 'No negative values';
                  if (numVal > 4) return 'Max GPA is 4.0';
                  return null;
                },
              ),
            ),
            if (_semesters.length > 1)
              IconButton(
                tooltip: 'Remove semester ${index + 1}',
                onPressed: () => _removeSemester(index),
                icon: const Icon(Icons.delete_outline),
                color: Theme.of(context).colorScheme.error,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
        child: Row(
          children: [
            const Icon(Icons.calendar_view_month_outlined, color: appPrimary),
            const SizedBox(width: 10),
            Text(
              '$totalSemesters ${totalSemesters == 1 ? 'semester' : 'semesters'}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCGPAResult() {
    return AnimatedBuilder(
      animation: _fadeAnimation,
      builder: (context, child) {
        return Opacity(
          opacity: _fadeAnimation.value,
          child: cgpa != null
              ? Card(
                  color: const Color(0xFFEAF5F2),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: const BorderSide(color: Color(0xFFC9E4DC)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 20,
                      horizontal: 18,
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.insights_outlined,
                          color: appSecondary,
                          size: 30,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text(
                            'Your CGPA: ${cgpa!.toStringAsFixed(2)}',
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: appSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        );
      },
    );
  }

  // Add 3-dot menu for feedback/logout and manage messages for admin
  Widget _buildPopupMenu(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    return FutureBuilder<bool>(
      future: _isAdmin(user),
      builder: (context, snapshot) {
        final isAdmin = snapshot.data ?? false;
        return PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert),
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          onSelected: (value) async {
            if (value == 'feedback') {
              if (user == null || user.isAnonymous) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('You must be signed in to do this action'),
                      backgroundColor: Colors.red,
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
                return;
              }
              await showFeedbackOrAdminScreen(context);
            } else if (value == 'logout') {
              await FirebaseAuth.instance.signOut();
              Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(builder: (_) => const EmailAuthScreen()),
                (route) => false,
              );
            } else if (value == 'manage_messages') {
              showManageMessagesDialog(context);
            } else if (value == 'editors') {
              // Navigate to manage editors screen
            } else if (value == 'logs') {
              // Navigate to view logs screen
            } else if (value == 'about_us') {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ContactUsScreen()),
              );
            }
          },
          itemBuilder: (context) => [
            if (isAdmin)
              PopupMenuItem(
                value: 'editors',
                child: Row(
                  children: const [
                    Icon(Icons.manage_accounts, color: Color(0xFF1976D2)),
                    SizedBox(width: 10),
                    Text('Manage Editors'),
                  ],
                ),
              ),
            if (isAdmin)
              PopupMenuItem(
                value: 'logs',
                child: Row(
                  children: const [
                    Icon(Icons.list_alt, color: Color(0xFF1976D2)),
                    SizedBox(width: 10),
                    Text('View Logs'),
                  ],
                ),
              ),
            if (isAdmin)
              PopupMenuItem(
                value: 'manage_messages',
                child: Row(
                  children: const [
                    Icon(Icons.message, color: Color(0xFF1976D2)),
                    SizedBox(width: 10),
                    Text('Manage Messages'),
                  ],
                ),
              ),
            PopupMenuItem(
              value: 'feedback',
              child: Row(
                children: const [
                  Icon(Icons.feedback_outlined, color: Color(0xFF1976D2)),
                  SizedBox(width: 10),
                  Text('Feedback'),
                ],
              ),
            ),
            PopupMenuItem(
              value: 'logout',
              child: Row(
                children: const [
                  Icon(Icons.logout, color: Color(0xFF1976D2)),
                  SizedBox(width: 10),
                  Text('Logout'),
                ],
              ),
            ),
            PopupMenuItem(
              value: 'about_us',
              child: Row(
                children: const [
                  Icon(Icons.contact_mail, color: Color(0xFF1976D2)),
                  SizedBox(width: 10),
                  Text('About Us'),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Future<bool> _isAdmin(User? user) async {
    if (user == null || user.email == null) return false;
    final response = await supa.Supabase.instance.client
        .from('Admins')
        .select('admin_Email')
        .eq('admin_Email', user.email!.toLowerCase())
        .maybeSingle();
    return response != null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: MediaQuery.viewInsetsOf(context).bottom == 0
          ? FloatingActionButton.extended(
              onPressed: _calculateCGPA,
              icon: const Icon(Icons.calculate_outlined),
              label: const Text('Calculate'),
            )
          : null,
      appBar: AppBar(
        title: const Text('CGPA Calculator'),
        actions: [_buildPopupMenu(context)],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 96),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildSummaryCard(),
                  const SizedBox(height: 14),
                  ...List.generate(_semesters.length, _buildSemesterTile),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _addSemester,
                      icon: const Icon(Icons.add),
                      label: const Text('Add Semester'),
                    ),
                  ),
                  const SizedBox(height: 20),
                  _buildCGPAResult(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class Semester {
  String gpa;

  Semester({required this.gpa});
}
