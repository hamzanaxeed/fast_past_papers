import 'package:fast_past_papers/CGPA_Calculator_Screen.dart';
import 'package:flutter/material.dart';
import 'SGPA_Calculator_Screen.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'feedback.dart';
import 'target_CGPA_Calculator.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'message_File.dart'; // <-- Add this import
import 'editor_Handling.dart'; // Add this import
import 'log.dart'; // Add this import
import 'view_Logs.dart'; // Add this import
import 'timeTable.dart';
import 'homeScreen.dart';
import 'authentications.dart';
import 'contact_Us.dart'; // Import Contact Us screen
import 'app_theme.dart';

class OptionsScreen extends StatelessWidget {
  const OptionsScreen({super.key});

  Widget _buildFeatureCard({
    required IconData icon,
    required String title,
    required String description,
    required VoidCallback onPressed,
  }) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onPressed,
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: appBorder),
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: appPrimary.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: appPrimary, size: 24),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Color(0xFF172B43),
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      description,
                      style: const TextStyle(
                        color: Color(0xFF526174),
                        fontSize: 13,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(
                Icons.arrow_forward_ios,
                size: 15,
                color: Color(0xFF718096),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Add 3-dot menu for feedback/logout and manage messages for admin
  Widget _buildPopupMenu(BuildContext context, {required bool isAdmin}) {
    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert),
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      onSelected: (value) async {
        if (value == 'feedback') {
          final user = FirebaseAuth.instance.currentUser;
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
          showManageMessagesDialog(context); // <-- Use from message_File.dart
        } else if (value == 'editors') {
          // Navigate to manage editors screen
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const EditorHandlingScreen()),
          );
        } else if (value == 'logs') {
          // Navigate to view logs screen (use ViewLogsScreen as in welcome_Screen)
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const ViewLogsScreen()),
          );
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
              Text('About us'),
            ],
          ),
        ),
      ],
    );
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

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _isAdmin(),
      builder: (context, snapshot) {
        final isAdmin = snapshot.data ?? false;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Choose an Option'),
            actions: [_buildPopupMenu(context, isAdmin: isAdmin)],
          ),
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth >= 640 ? 2 : 1;
                final featureCards = <Widget>[
                  _buildFeatureCard(
                    icon: Icons.menu_book_outlined,
                    title: 'See Subjects',
                    description: 'Browse subjects and past papers',
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const PastPaperHomeScreen(),
                      ),
                    ),
                  ),
                  _buildFeatureCard(
                    icon: Icons.calculate_outlined,
                    title: 'Calculate SGPA',
                    description: 'Estimate your semester GPA',
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const SgpaCalculatorScreen(),
                      ),
                    ),
                  ),
                  _buildFeatureCard(
                    icon: Icons.school_outlined,
                    title: 'Calculate CGPA',
                    description: 'Track GPA across semesters',
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const CgpaCalculatorScreen(),
                      ),
                    ),
                  ),
                  _buildFeatureCard(
                    icon: Icons.flag_outlined,
                    title: 'Target CGPA Calculator',
                    description: 'Plan the SGPA needed for your goal',
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const TargetCgpaCalculatorScreen(),
                      ),
                    ),
                  ),
                  _buildFeatureCard(
                    icon: Icons.calendar_month_outlined,
                    title: 'See Time Table',
                    description: 'View and manage timetable files',
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const TimeTableScreen(),
                      ),
                    ),
                  ),
                ];
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 28, 20, 32),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 900),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Study tools',
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Choose a feature to get started.',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                          const SizedBox(height: 22),
                          if (columns == 1)
                            Column(
                              children: [
                                for (
                                  var index = 0;
                                  index < featureCards.length;
                                  index++
                                )
                                  Padding(
                                    padding: EdgeInsets.only(
                                      bottom: index == featureCards.length - 1
                                          ? 0
                                          : 12,
                                    ),
                                    child: SizedBox(
                                      width: double.infinity,
                                      child: featureCards[index],
                                    ),
                                  ),
                              ],
                            )
                          else
                            GridView(
                              gridDelegate:
                                  const SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: 2,
                                    mainAxisSpacing: 12,
                                    crossAxisSpacing: 12,
                                    mainAxisExtent: 128,
                                  ),
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              children: featureCards,
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}
