import 'package:flutter/material.dart';
import '../models/app_ad.dart';
import '../widgets/ad_dialog.dart';
import 'app_log.dart';
import 'db.dart';

class AdService {
  AdService._();

  static bool _shownThisSession = false;

  /// Fetches the active popup ad from Firebase RTDB and displays it upon opening.
  static Future<void> showAdIfAvailable(BuildContext context) async {
    if (_shownThisSession) return;
    try {
      AppLog.d('ad: fetching popup_ad');
      final snap = await Db.ref('popup_ad')
          .get()
          .timeout(const Duration(seconds: 12));
      AppLog.d('ad: exists=${snap.exists} value=${snap.value}');
      if (!snap.exists || snap.value == null) return;

      final val = snap.value;
      if (val is! Map) return;

      final ad = AppAd.fromMap(val);
      if (!ad.isValid) {
        AppLog.d('ad: not valid (enabled=${ad.enabled})');
        return;
      }

      _shownThisSession = true;
      if (!context.mounted) return;

      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        routeSettings: const RouteSettings(name: '/app_ad'),
        builder: (_) => AdDialog(ad: ad),
      );
    } catch (e) {
      AppLog.d('ad: ERROR ${e.runtimeType}: $e');
    }
  }

  /// Reset session flag (e.g. for testing or app reopen)
  static void resetSession() {
    _shownThisSession = false;
  }
}