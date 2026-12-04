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

class SgpaCalculatorScreen extends StatefulWidget {
  const SgpaCalculatorScreen({Key? key}) : super(key: key);

  @override
  State<SgpaCalculatorScreen> createState() => _SgpaCalculatorScreenState();
}

class _SgpaCalculatorScreenState extends State<SgpaCalculatorScreen>
    with SingleTickerProviderStateMixin {
  final List<Subject> _subjects = [Subject(name: '', grade: 'A', credits: 3)];
  final List<TextEditingController> _nameControllers = [
    TextEditingController(),
  ];
  final List<TextEditingController> _creditControllers = [
    TextEditingController(text: '3'),
  ];
  final List<String> _gradeControllers = ['A'];

  final Map<String, double> gradePoints = {
    "A+": 4.00,
    "A": 4.00,
    "A-": 3.67,
    "B+": 3.33,
    "B": 3.00,
    "B-": 2.67,
    "C+": 2.33,
    "C": 2.00,
    "C-": 1.67,
    "D+": 1.33,
    "D": 1.00,
  };

  double? sgpa;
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
    _loadSavedSubjects();
    super.initState();
  }

  Future<void> _loadSavedSubjects() async {
    final prefs = await SharedPreferences.getInstance();
    final names = prefs.getStringList('sgpa_names');
    final grades = prefs.getStringList('sgpa_grades');
    final credits = prefs.getStringList('sgpa_credits');
    setState(() {
      _subjects.clear();
      _nameControllers.clear();
      _creditControllers.clear();
      _gradeControllers.clear();
      if (names != null &&
          grades != null &&
          credits != null &&
          names.length == grades.length &&
          grades.length == credits.length &&
          names.isNotEmpty) {
        for (int i = 0; i < names.length; i++) {
          _subjects.add(
            Subject(
              name: names[i],
              grade: grades[i],
              credits: int.tryParse(credits[i]) ?? 0,
            ),
          );
          _nameControllers.add(TextEditingController(text: names[i]));
          _creditControllers.add(TextEditingController(text: credits[i]));
          _gradeControllers.add(grades[i]);
        }
      } else {
        _subjects.add(Subject(name: '', grade: 'A', credits: 3));
        _nameControllers.add(TextEditingController());
        _creditControllers.add(TextEditingController(text: '3'));
        _gradeControllers.add('A');
      }
    });
  }

  Future<void> _saveSubjects() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      'sgpa_names',
      _subjects.map((s) => s.name).toList(),
    );
    await prefs.setStringList(
      'sgpa_grades',
      _subjects.map((s) => s.grade).toList(),
    );
    await prefs.setStringList(
      'sgpa_credits',
      _subjects.map((s) => s.credits.toString()).toList(),
    );
  }

  void _addSubject() {
    setState(() {
      _subjects.add(Subject(name: '', grade: 'A', credits: 3));
      _nameControllers.add(TextEditingController());
      _creditControllers.add(TextEditingController(text: '3'));
      _gradeControllers.add('A');
    });
    _saveSubjects();
  }

  void _removeSubject(int index) {
    if (_subjects.length > 1) {
      setState(() {
        _subjects.removeAt(index);
        _nameControllers.removeAt(index);
        _creditControllers.removeAt(index);
        _gradeControllers.removeAt(index);
      });
      _saveSubjects();
    }
  }

  void _calculateSGPA() async {
    double totalGradePoints = 0;
    int totalCredits = 0;
    bool hasError = false;

    for (int i = 0; i < _subjects.length; i++) {
      final name = _nameControllers[i].text;
      final grade = _gradeControllers[i];
      final credits = int.tryParse(_creditControllers[i].text) ?? 0;
      final gp = gradePoints[grade];
      if (gp == null || credits <= 0) {
        hasError = true;
        break;
      }
      _subjects[i].name = name;
      _subjects[i].grade = grade;
      _subjects[i].credits = credits;
      totalGradePoints += gp * credits;
      totalCredits += credits;
    }

    if (hasError || totalCredits == 0) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Please enter valid grades and credits for all subjects.',
            ),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      setState(() {
        sgpa = null;
      });
      return;
    }

    setState(() {
      sgpa = totalGradePoints / totalCredits;
      _controller.forward(from: 0);
    });
    await _saveSubjects();
  }

  int get totalCredits => _subjects.fold(0, (sum, subj) => sum + subj.credits);
  int get totalSubjects => _subjects.length;

  Widget _buildSubjectTile(int index) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: appPrimary.withOpacity(0.1),
                  child: Text(
                    "${index + 1}",
                    style: const TextStyle(
                      color: appPrimary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _nameControllers[index],
                    decoration: const InputDecoration(
                      labelText: 'Subject Name',
                      isDense: true,
                      prefixIcon: Icon(Icons.edit_outlined),
                    ),
                    onChanged: (value) {
                      _subjects[index].name = value;
                      _saveSubjects();
                    },
                    validator: (value) {
                      if (value == null || value.isEmpty) return null;
                      if (value.trim().isEmpty) return 'Enter subject name';
                      return null;
                    },
                  ),
                ),
                const SizedBox(width: 8),
                if (_subjects.length > 1)
                  IconButton(
                    tooltip: 'Remove subject ${index + 1}',
                    icon: const Icon(Icons.delete_outline),
                    color: Theme.of(context).colorScheme.error,
                    onPressed: () => _removeSubject(index),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<String>(
                    value: _gradeControllers[index],
                    decoration: const InputDecoration(
                      labelText: 'Grade',
                      isDense: true,
                      prefixIcon: Icon(Icons.grade_outlined),
                    ),
                    items: gradePoints.keys.map((String grade) {
                      return DropdownMenuItem<String>(
                        value: grade,
                        child: Text(grade),
                      );
                    }).toList(),
                    onChanged: (value) {
                      setState(() {
                        _gradeControllers[index] = value!;
                        _subjects[index].grade = value;
                        _saveSubjects();
                      });
                    },
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  flex: 2,
                  child: TextFormField(
                    controller: _creditControllers[index],
                    decoration: const InputDecoration(
                      labelText: 'Credits',
                      isDense: true,
                      prefixIcon: Icon(Icons.numbers),
                    ),
                    keyboardType: TextInputType.number,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    onChanged: (value) {
                      if (value.startsWith('-')) return;
                      _subjects[index].credits = int.tryParse(value) ?? 0;
                      _saveSubjects();
                    },
                    validator: (value) {
                      if (value == null || value.isEmpty) return null;
                      final numVal = int.tryParse(value);
                      if (numVal == null) return 'Enter a valid number';
                      if (numVal < 0) return 'No negative values';
                      if (numVal == 0) return 'Credits required';
                      return null;
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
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
              onPressed: _calculateSGPA,
              icon: const Icon(Icons.calculate_outlined),
              label: const Text('Calculate'),
            )
          : null,
      appBar: AppBar(
        title: const Text('SGPA Calculator'),
        actions: [_buildPopupMenu(context)],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 96),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildSummaryCard(),
                  const SizedBox(height: 14),
                  ...List.generate(_subjects.length, _buildSubjectTile),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _addSubject,
                      icon: const Icon(Icons.add),
                      label: const Text('Add Subject'),
                    ),
                  ),
                  const SizedBox(height: 20),
                  _buildSGPAResult(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSummaryCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
        child: Wrap(
          spacing: 20,
          runSpacing: 8,
          children: [
            _SummaryItem(
              icon: Icons.list_alt,
              label: '$totalSubjects subjects',
            ),
            _SummaryItem(
              icon: Icons.numbers,
              label: '$totalCredits total credits',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSGPAResult() {
    return AnimatedBuilder(
      animation: _fadeAnimation,
      builder: (context, child) {
        return Opacity(
          opacity: _fadeAnimation.value,
          child: sgpa != null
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
                            'Your SGPA: ${sgpa!.toStringAsFixed(2)}',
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
}

class _SummaryItem extends StatelessWidget {
  const _SummaryItem({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 19, color: appPrimary),
        const SizedBox(width: 8),
        Text(label, style: Theme.of(context).textTheme.titleMedium),
      ],
    );
  }
}

class Subject {
  String name;
  String grade;
  int credits;

  Subject({required this.name, required this.grade, required this.credits});
}
