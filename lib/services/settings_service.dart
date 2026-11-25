import 'package:shared_preferences/shared_preferences.dart';

/// App settings (stored on phone).
class SettingsService {
  SettingsService._();
  static const _kOpenWhatsApp = 'setting_open_whatsapp_after_scan';

  /// true  = open WhatsApp right after scan (default, old behaviour).
  /// false = only save the contact.
  static Future<bool> openWhatsAppAfterScan() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    return prefs.getBool(_kOpenWhatsApp) ?? true;
  }

  static Future<void> setOpenWhatsAppAfterScan(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kOpenWhatsApp, value);
  }
}