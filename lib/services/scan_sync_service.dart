import 'package:firebase_database/firebase_database.dart';
import 'auth_service.dart';
import 'app_log.dart';
import 'card_parser.dart';
import 'db.dart';
import 'storage_service.dart';
import '../models/contact_entry.dart';

/// Saves every scan under  users/{uid}/scans/{scanId}  and bumps  users/{uid}/scanCount.
class ScanSyncService {
  ScanSyncService._();

  /// Writes scan data + increments count in ONE atomic update.
  /// Returns the scanId (used later to attach the photo URL), or null if not logged in.
  /// Does not wait for the server, so it never blocks the scanner when offline.
  static String? recordScan(CardInfo info, List<ContactEntry> entries) {
    final uid = AuthService.instance.currentUser?.uid;
    if (uid == null) return null;

    final root = Db.ref('users/$uid');
    final scanId = root.child('scans').push().key;
    if (scanId == null) return null;

    root.update({
      'scans/$scanId': {
        'name': info.name ?? '',
        'email': info.email ?? '',
        'numbers': entries.map((e) => e.display).toList(),
        'waNumbers': entries.map((e) => e.number).toList(),
        'photoUrl': '',
        'scannedAt': ServerValue.timestamp,
      },
      'scanCount': ServerValue.increment(1),
      'lastScanAt': ServerValue.timestamp,
    }).catchError((_) {});

    return scanId;
  }

  static Future<void> attachPhoto(String scanId, String url) async {
    final uid = AuthService.instance.currentUser?.uid;
    if (uid == null) return;
    try {
      await Db.ref('users/$uid/scans/$scanId/photoUrl').set(url);
    } catch (_) {}
  }

  /// Pulls users/{uid}/scans into local storage. Runs once per user per install
  /// (new login on a new device, reinstall, cleared app data). Later it is skipped,
  /// so deleted / cleared entries do not come back. Returns true if list changed.
  static Future<bool> restoreFromCloud() async {
    final uid = AuthService.instance.currentUser?.uid;
    if (uid == null) return false;
    await StorageService.migrateLegacy();
    // Skip only if already restored AND local list not empty.
    // (flag can survive reinstall via Android auto-backup while entries are gone)
    if (await StorageService.isRestored() &&
        (await StorageService.loadAll()).isNotEmpty) {
      return false;
    }
    try {
      // No orderByChild/limit: avoids missing .indexOn problems. Sorted below.
      final snap = await Db.ref('users/$uid/scans')
          .get()
          .timeout(const Duration(seconds: 20));
      AppLog.d('restoreFromCloud: exists=${snap.exists} type=${snap.value.runtimeType}');
      final out = <ContactEntry>[];
      final v = snap.value;
      if (v is Map) {
        v.forEach((sid, raw) {
          if (raw is! Map) return;
          final ts = raw['scannedAt'];
          final at = ts is int
              ? DateTime.fromMillisecondsSinceEpoch(ts)
              : DateTime.now();
          final name = (raw['name'] ?? '').toString();
          final email = (raw['email'] ?? '').toString();
          final wa = (raw['waNumbers'] is List) ? List.from(raw['waNumbers']) : [];
          final disp = (raw['numbers'] is List) ? List.from(raw['numbers']) : [];
          for (var i = 0; i < wa.length; i++) {
            final n = wa[i].toString();
            if (n.isEmpty) continue;
            out.add(ContactEntry(
              id: '${sid}_$i',
              number: n,
              display: i < disp.length ? disp[i].toString() : n,
              name: name.isEmpty ? null : name,
              email: email.isEmpty ? null : email,
              scannedAt: at,
            ));
          }
        });
      }
      out.sort((a, b) => b.scannedAt.compareTo(a.scannedAt));
      await StorageService.mergeAll(out);
      await StorageService.markRestored(); // only after successful fetch
      return out.isNotEmpty;
    } catch (e, st) {
      AppLog.d('restoreFromCloud FAILED ${e.runtimeType}: $e\n$st');
      return false; // offline: retry next app open
    }
  }
}