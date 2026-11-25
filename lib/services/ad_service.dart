import 'package:flutter/material.dart';
import '../models/app_ad.dart';
import '../widgets/ad_dialog.dart';
import 'db.dart';

class AdService {
  AdService._();

  static bool _shownThisSession = false;

  /// Fetches the active popup ad from Firebase RTDB and displays it upon opening.
  static Future<void> showAdIfAvailable(BuildContext context) async {
    if (_shownThisSession) return;
    try {
      final snap = await Db.ref('popup_ad').get();
      if (!snap.exists || snap.value == null) return;

      final val = snap.value;
      if (val is! Map) return;

      final ad = AppAd.fromMap(val);
      if (!ad.isValid) return;

      _shownThisSession = true;
      if (!context.mounted) return;

      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        routeSettings: const RouteSettings(name: '/app_ad'),
        builder: (_) => AdDialog(ad: ad),
      );
    } catch (e) {
      debugPrint('AdService error: $e');
    }
  }

  /// Reset session flag (e.g. for testing or app reopen)
  static void resetSession() {
    _shownThisSession = false;
  }
}
