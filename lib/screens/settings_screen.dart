import 'package:flutter/material.dart';
import '../services/settings_service.dart';
import '../theme/app_theme.dart';
import '../widgets/light_app_bar.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool? _openWa; // null while loading

  @override
  void initState() {
    super.initState();
    SettingsService.openWhatsAppAfterScan().then((v) {
      if (mounted) setState(() => _openWa = v);
    });
  }

  Future<void> _set(bool v) async {
    setState(() => _openWa = v);
    await SettingsService.setOpenWhatsAppAfterScan(v);
  }

  @override
  Widget build(BuildContext context) {
    final v = _openWa;
    return Scaffold(
      appBar: lightAppBar('Settings'),
      body: v == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text('After scanning a card',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                ),
                Card(
                  child: Column(
                    children: [
                      RadioListTile<bool>(
                        value: true,
                        groupValue: v,
                        activeColor: AppColors.red,
                        onChanged: (x) => _set(x ?? true),
                        title: const Text('Open WhatsApp'),
                        subtitle: const Text(
                            'Contact is saved and WhatsApp chat opens right away.'),
                      ),
                      const Divider(height: 1),
                      RadioListTile<bool>(
                        value: false,
                        groupValue: v,
                        activeColor: AppColors.red,
                        onChanged: (x) => _set(x ?? false),
                        title: const Text('Only save contact'),
                        subtitle: const Text(
                            'Contact is saved. WhatsApp does not open. Tap an entry to chat later.'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}