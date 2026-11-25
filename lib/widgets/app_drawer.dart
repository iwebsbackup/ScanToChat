import 'package:flutter/material.dart';
import '../screens/about_screen.dart';
import '../screens/my_account_screen.dart';
import '../screens/notifications_screen.dart';
import '../screens/privacy_policy_screen.dart';
import '../screens/settings_screen.dart';
import '../services/auth_service.dart';
import '../theme/app_theme.dart';

class AppDrawer extends StatelessWidget {
  final VoidCallback onClearHistory;
  final VoidCallback onExportCsv;

  const AppDrawer({
    super.key,
    required this.onClearHistory,
    required this.onExportCsv,
  });

  Future<void> _confirm(
    BuildContext context, {
    required String title,
    required String message,
    required String action,
    required VoidCallback onYes,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
        actions: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(action),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    if (ok == true) onYes();
  }

  void _go(BuildContext context, Widget screen) {
    Navigator.pop(context);
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    final name = (user?.displayName ?? '').trim();
    final email = user?.email ?? '';
    final photo = user?.photoURL;
    final initial = (name.isNotEmpty ? name : email).trim();

    return Drawer(
      child: Column(
        children: [
          // ── Header: avatar + email only ──
          Container(
            width: double.infinity,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF2E2929), AppColors.black],
              ),
            ),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
                child: Row(
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      padding: const EdgeInsets.all(2.5),
                      decoration: const BoxDecoration(
                          color: AppColors.red, shape: BoxShape.circle),
                      child: CircleAvatar(
                        backgroundColor: Colors.white,
                        backgroundImage:
                            (photo != null && photo.isNotEmpty) ? NetworkImage(photo) : null,
                        child: (photo == null || photo.isEmpty)
                            ? Text(
                                initial.isEmpty ? '?' : initial[0].toUpperCase(),
                                style: const TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.black),
                              )
                            : null,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        email.isNotEmpty ? email : 'Scan2Chat',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Container(height: 3, color: AppColors.red),

          // ── Items ──
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 10),
              children: [
                _item(context, Icons.person_outline_rounded, 'My Account',
                    () => _go(context, const MyAccountScreen())),
                _item(context, Icons.notifications_outlined, 'Notifications',
                    () => _go(context, const NotificationsScreen())),
                _item(context, Icons.file_download_outlined, 'Export Contacts', () {
                  Navigator.pop(context);
                  onExportCsv();
                }),
                _item(context, Icons.delete_outline_rounded, 'Clear History', () {
                  Navigator.pop(context);
                  _confirm(
                    context,
                    title: 'Clear history?',
                    message: 'All scanned contacts on this phone will be removed.',
                    action: 'Clear',
                    onYes: onClearHistory,
                  );
                }),
                _item(context, Icons.info_outline_rounded, 'About Us',
                    () => _go(context, const AboutScreen())),
                _item(context, Icons.privacy_tip_outlined, 'Privacy Policy',
                    () => _go(context, const PrivacyPolicyScreen())),
                _item(context, Icons.settings_outlined, 'Settings',
                    () => _go(context, const SettingsScreen())),
              ],
            ),
          ),

          // ── Logout (pinned bottom) ──
          const Divider(height: 1),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              child: ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                leading: const Icon(Icons.logout_rounded, color: AppColors.red),
                title: const Text('Logout',
                    style: TextStyle(color: AppColors.red, fontWeight: FontWeight.w700)),
                onTap: () {
                  Navigator.pop(context);
                  _confirm(
                    context,
                    title: 'Logout?',
                    message: 'You will need to sign in again.',
                    action: 'Logout',
                    onYes: () => AuthService.instance.signOut(),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _item(BuildContext context, IconData icon, String title, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        visualDensity: const VisualDensity(vertical: -0.5),
        leading: Icon(icon, color: AppColors.black, size: 22),
        title: Text(
          title,
          style: const TextStyle(
            color: AppColors.black,
            fontSize: 15,
            fontWeight: FontWeight.w500,
          ),
        ),
        trailing: const Icon(Icons.chevron_right_rounded, color: Colors.black26, size: 20),
        onTap: onTap,
      ),
    );
  }
}
