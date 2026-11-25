import 'package:flutter/material.dart';
import '../services/auth_service.dart';
import '../theme/app_theme.dart';
import '../widgets/light_app_bar.dart';

class MyAccountScreen extends StatelessWidget {
  const MyAccountScreen({super.key});

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    final name = (user?.displayName ?? '').trim();
    final email = user?.email ?? '';
    final photo = user?.photoURL;
    final seed = (name.isNotEmpty ? name : email).trim();

    final isGoogle =
        user?.providerData.any((p) => p.providerId == 'google.com') ?? false;
    final created = user?.metadata.creationTime;
    final since = created == null
        ? '—'
        : '${created.day} ${_months[created.month - 1]} ${created.year}';

    return Scaffold(
      appBar: lightAppBar('My Account'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 28, 16, 24),
        children: [
          Center(
            child: Container(
              width: 104,
              height: 104,
              padding: const EdgeInsets.all(3),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [AppColors.red, AppColors.redDark],
                ),
              ),
              child: CircleAvatar(
                backgroundColor: Colors.white,
                backgroundImage:
                    (photo != null && photo.isNotEmpty) ? NetworkImage(photo) : null,
                child: (photo == null || photo.isEmpty)
                    ? Text(
                        seed.isEmpty ? '?' : seed[0].toUpperCase(),
                        style: const TextStyle(
                            fontSize: 40,
                            fontWeight: FontWeight.w800,
                            color: AppColors.black),
                      )
                    : null,
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (name.isNotEmpty)
            Text(
              name,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
            ),
          if (email.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              email,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.muted, fontSize: 14.5),
            ),
          ],
          const SizedBox(height: 28),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.line),
              boxShadow: kSoftShadow,
            ),
            child: Column(
              children: [
                if (name.isNotEmpty)
                  _InfoRow(icon: Icons.person_outline_rounded, label: 'Name', value: name),
                if (name.isNotEmpty) const Divider(indent: 66),
                _InfoRow(
                  icon: Icons.mail_outline_rounded,
                  label: 'Email',
                  value: email.isEmpty ? '—' : email,
                ),
                const Divider(indent: 66),
                _InfoRow(
                  icon: Icons.verified_user_outlined,
                  label: 'Sign-in method',
                  value: isGoogle ? 'Google' : 'Email & password',
                ),
                const Divider(indent: 66),
                _InfoRow(
                  icon: Icons.calendar_today_outlined,
                  label: 'Member since',
                  value: since,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  const _InfoRow({required this.icon, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.redSoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 19, color: AppColors.red),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                const SizedBox(height: 1),
                Text(value,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
