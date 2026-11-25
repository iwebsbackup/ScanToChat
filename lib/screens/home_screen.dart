import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons/hugeicons.dart';
import '../services/ad_service.dart';
import '../services/push_service.dart';
import '../services/auth_service.dart';
import '../models/contact_entry.dart';
import '../services/card_parser.dart';
import '../services/contacts_service.dart';
import '../services/csv_export_service.dart';
import '../services/imgbb_service.dart';
import '../services/phone_extractor.dart';
import '../services/scan_sync_service.dart';
import '../services/settings_service.dart';
import '../services/storage_service.dart';
import '../services/whatsapp_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_drawer.dart';
import '../widgets/edit_entry_dialog.dart';
import '../widgets/entry_tile.dart';
import 'scan_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  /// Ignore the same number for this long (prevents a loop when returning from WhatsApp).
  static const _cooldown = Duration(seconds: 20);

  List<ContactEntry> _entries = [];
  final Map<String, DateTime> _recent = {};
  bool _handling = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    StorageService.migrateLegacy().then((_) => _loadEntries());
    // Restore old scans from cloud (new device / reinstall / re-login), then refresh.
    ScanSyncService.restoreFromCloud().then((changed) {
      if (changed) _loadEntries();
    });
    final uid = AuthService.instance.currentUser?.uid;
    if (uid != null) PushService.registerUser(uid);
    PushService.homeOpened();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AdService.showAdIfAvailable(context);
    });
  }

  @override
  void dispose() {
    PushService.homeClosed();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back from WhatsApp: refresh the list so the new entry shows up.
    if (state == AppLifecycleState.resumed) _loadEntries();
  }

  Future<void> _loadEntries() async {
    final entries = await StorageService.loadAll();
    if (!mounted) return;
    setState(() => _entries = entries);
  }

  /// Scanner found a card: open WhatsApp first, then save the entry.
  /// Numbers not seen in the last [_cooldown]. Pure check - changes nothing.
  List<String> _freshNumbers(CardInfo info) {
    final now = DateTime.now();
    return info.numbers
        .where((n) => _recent[n] == null || now.difference(_recent[n]!) > _cooldown)
        .toList();
  }

  bool _canCapture(CardInfo info) => !_handling && _freshNumbers(info).isNotEmpty;

  /// Upload card photo to imgbb, then attach URL to users/{uid}/scans/{scanId}.
  Future<void> _uploadPhoto(File photo, String scanId) async {
    try {
      final url = await ImgbbService.upload(photo);
      if (url != null) await ScanSyncService.attachPhoto(scanId, url);
    } finally {
      try {
        await photo.delete();
      } catch (_) {}
    }
  }

  Future<void> _onDetected(CardInfo info, File? photo) async {
    if (_handling) return;

    final now = DateTime.now();
    _recent.removeWhere((_, t) => now.difference(t) > _cooldown);
    final fresh = _freshNumbers(info);
    if (fresh.isEmpty) return;

    _handling = true;
    try {
      for (final n in fresh) {
        _recent[n] = now;
      }

      final newEntries = fresh
          .map((n) => ContactEntry(
                id: '${DateTime.now().microsecondsSinceEpoch}_$n',
                number: PhoneExtractor.toWhatsAppFormat(n),
                display: PhoneExtractor.toDisplayFormat(n),
                name: info.name,
                email: info.email,
                scannedAt: DateTime.now(),
              ))
          .toList();

      // 0) Cloud: save scan data + count +1 (instant, no waiting), upload photo in background.
      final scanId = ScanSyncService.recordScan(info, newEntries);
      if (photo != null) {
        if (scanId != null) {
          unawaited(_uploadPhoto(photo, scanId));
        } else {
          unawaited(photo.delete().catchError((_) => photo));
        }
      }

      // 1) Open WhatsApp first (only when exactly one number was found
      //    and the user wants it - Settings).
      final openWa = await SettingsService.openWhatsAppAfterScan();
      Future<bool>? opening;
      if (openWa && newEntries.length == 1) {
        opening = WhatsAppService.openChat(newEntries.first.number);
      }

      // 2) Save right after. If the number already exists, the old entry is
      //    updated and moved to the top - no duplicate is created.
      final saved = <ContactEntry>[];
      for (final entry in newEntries) {
        var s = await StorageService.upsert(entry);
        // Save to phone contacts (only once per number).
        if (!s.savedToPhone && await ContactsService.saveToPhone(s)) {
          s = ContactEntry(
            id: s.id,
            number: s.number,
            display: s.display,
            name: s.name,
            email: s.email,
            scannedAt: s.scannedAt,
            savedToPhone: true,
          );
          await StorageService.update(s);
        }
        saved.add(s);
      }
      if (mounted) {
        setState(() {
          for (final s in saved.reversed) {
            _entries.removeWhere((e) => e.id == s.id);
            _entries.insert(0, s);
          }
        });
      }
      HapticFeedback.mediumImpact();

      if (opening != null) {
        await opening;
      } else if (!openWa) {
        _showMessage(newEntries.length == 1
            ? 'Contact saved'
            : '${newEntries.length} contacts saved');
      } else {
        _showMessage('${newEntries.length} numbers found. Tap an entry to open WhatsApp.');
      }
    } catch (e) {
      _showMessage('Error: $e');
    } finally {
      _handling = false;
    }
  }

  Future<void> _handleAction(ContactEntry entry, EntryAction action) async {
    switch (action) {
      case EntryAction.view:
        _showViewDialog(entry);
        break;
      case EntryAction.edit:
        await _handleEdit(entry);
        break;
      case EntryAction.delete:
        await _handleDelete(entry);
        break;
    }
  }

  void _showViewDialog(ContactEntry entry) {
    final hasName = entry.name != null && entry.name!.isNotEmpty;
    final hasEmail = entry.email != null && entry.email!.isNotEmpty;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Contact details',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              _DetailRow(
                  icon: Icons.phone_rounded, label: 'Number', value: entry.display),
              if (hasName)
                _DetailRow(
                    icon: Icons.person_rounded, label: 'Name', value: entry.name!),
              if (hasEmail)
                _DetailRow(
                    icon: Icons.mail_rounded, label: 'Email', value: entry.email!),
              _DetailRow(
                  icon: Icons.schedule_rounded,
                  label: 'Scanned',
                  value: formatEntryTime(entry.scannedAt)),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _handleEdit(entry);
                      },
                      icon: const Icon(Icons.edit_outlined, size: 20),
                      label: const Text('Edit'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        WhatsAppService.openChat(entry.number);
                      },
                      icon: const Icon(Icons.chat_rounded, size: 20),
                      label: const Text('WhatsApp'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleEdit(ContactEntry entry) async {
    final result = await showEditDialog(context, entry);
    if (result == null) return;

    final newWaNumber = PhoneExtractor.toWhatsAppFormat(result.number);
    if (await StorageService.numberExists(newWaNumber, exceptId: entry.id)) {
      _showMessage('This number is already saved in another entry.');
      return;
    }

    final updated = ContactEntry(
      id: entry.id,
      number: newWaNumber,
      display: PhoneExtractor.toDisplayFormat(result.number),
      name: result.name,
      email: result.email,
      scannedAt: entry.scannedAt,
      savedToPhone: entry.savedToPhone,
    );
    await StorageService.update(updated);
    setState(() {
      final idx = _entries.indexWhere((e) => e.id == entry.id);
      if (idx != -1) _entries[idx] = updated;
    });
    _showMessage('Entry updated successfully');
  }

  Future<void> _handleDelete(ContactEntry entry) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: Container(
          width: 52,
          height: 52,
          decoration: const BoxDecoration(
              color: AppColors.redSoft, shape: BoxShape.circle),
          child: const Icon(Icons.delete_outline_rounded,
              color: AppColors.red, size: 26),
        ),
        title: const Text('Delete entry?', textAlign: TextAlign.center),
        content: Text('${entry.display} will be permanently deleted.',
            textAlign: TextAlign.center),
        actionsAlignment: MainAxisAlignment.center,
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
        actions: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Delete'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    if (confirm != true) return;

    await StorageService.delete(entry.id);
    setState(() => _entries.removeWhere((e) => e.id == entry.id));
    _showMessage('Entry deleted');
  }

  void _showMessage(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _exportCsv() async {
    if (_entries.isEmpty) {
      _showMessage('No contacts to export');
      return;
    }
    try {
      await CsvExportService.exportAndShare(_entries);
    } catch (e) {
      _showMessage('Export failed: $e');
    }
  }

  /// Saves every not-yet-saved scanned contact into the phone's contacts.
  Future<void> _saveAllToPhone() async {
    final pending = _entries.where((e) => !e.savedToPhone).toList();
    if (_entries.isEmpty) {
      _showMessage('No contacts to save');
      return;
    }
    if (pending.isEmpty) {
      _showMessage('All contacts already saved');
      return;
    }
    _showMessage('Saving ${pending.length} contacts...');
    try {
      final (saved, failed) = await ContactsService.saveAllToPhone(pending);
      for (final e in saved) {
        await StorageService.update(ContactEntry(
          id: e.id,
          number: e.number,
          display: e.display,
          name: e.name,
          email: e.email,
          scannedAt: e.scannedAt,
          savedToPhone: true,
        ));
      }
      await _loadEntries();
      _showMessage(failed == 0
          ? '${saved.length} contacts saved to phone'
          : '${saved.length} saved, $failed failed');
    } on StateError {
      _showMessage('Contacts permission denied');
    } catch (e) {
      _showMessage('Save failed: $e');
    }
  }

  Future<void> _clearHistory() async {
    await StorageService.clearAll();
    setState(() => _entries = []);
    _showMessage('History cleared');
  }

  /// Scanner opens ONLY from the Scan Now button.
  Future<void> _openScanner() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ScanScreen(onDetected: _onDetected, canCapture: _canCapture),
      ),
    );
    _loadEntries();
  }

  bool _isToday(DateTime d) {
    final n = DateTime.now();
    return d.year == n.year && d.month == n.month && d.day == n.day;
  }

  @override
  Widget build(BuildContext context) {
    final total = _entries.length;
    final today = _entries.where((e) => _isToday(e.scannedAt)).length;
    final saved = _entries.where((e) => e.savedToPhone).length;
    const iconColor = AppColors.black;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: AppColors.black,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        systemOverlayStyle: SystemUiOverlayStyle.dark,
        titleTextStyle: const TextStyle(
          color: AppColors.black,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: const Color(0xFFEAE6E6)),
        ),
        leading: Builder(
          builder: (ctx) => IconButton(
            tooltip: 'Menu',
            icon: HugeIcon(
              icon: HugeIcons.strokeRoundedMenu02,
              size: 24.0,
              color: iconColor,
              strokeWidth: 1.5,
            ),
            onPressed: () => Scaffold.of(ctx).openDrawer(),
          ),
        ),
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.asset(
              'assets/images/logo.png',
              height: 30,
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
            const SizedBox(width: 10),
            const Text('Scan2Chat'),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Save all to phone contacts',
            icon: HugeIcon(
              icon: HugeIcons.strokeRoundedSave,
              size: 24.0,
              color: iconColor,
              strokeWidth: 1.5,
            ),
            onPressed: _saveAllToPhone,
          ),
          IconButton(
            tooltip: 'Export contacts (CSV)',
            icon: HugeIcon(
              icon: HugeIcons.strokeRoundedArrowDown03,
              size: 24.0,
              color: iconColor,
              strokeWidth: 1.5,
            ),
            onPressed: _exportCsv,
          ),
        ],
      ),
      drawer: AppDrawer(
        onClearHistory: _clearHistory,
        onExportCsv: _exportCsv,
      ),
      body: RefreshIndicator(
        color: AppColors.red,
        onRefresh: _loadEntries,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: _HeroCard(
                total: total,
                today: today,
                saved: saved,
                onScan: _openScanner,
              ),
            ),
            if (_entries.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: _EmptyState(),
              )
            else ...[
              SliverToBoxAdapter(child: _SectionHeader(text: 'Recent scans', count: total)),
              SliverList.builder(
                itemCount: _entries.length,
                itemBuilder: (context, i) {
                  final entry = _entries[i];
                  final tile = EntryTile(
                    entry: entry,
                    onTap: () => WhatsAppService.openChat(entry.number),
                    onAction: (action) => _handleAction(entry, action),
                  );
                  return i < 8
                      ? _FadeSlideIn(key: ValueKey(entry.id), index: i, child: tile)
                      : KeyedSubtree(key: ValueKey(entry.id), child: tile);
                },
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 28)),
            ],
          ],
        ),
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  final int total;
  final int today;
  final int saved;
  final VoidCallback onScan;
  const _HeroCard({
    required this.total,
    required this.today,
    required this.saved,
    required this.onScan,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Container(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF2E2929), AppColors.black],
          ),
          borderRadius: BorderRadius.circular(24),
          boxShadow: const [
            BoxShadow(color: Color(0x331D1B1B), blurRadius: 24, offset: Offset(0, 10)),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: Stack(
            children: [
              Positioned(
                right: -44,
                top: -44,
                child: Container(
                  width: 160,
                  height: 160,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.red.withValues(alpha: 0.20),
                  ),
                ),
              ),
              Positioned(
                right: 40,
                bottom: -56,
                child: Container(
                  width: 110,
                  height: 110,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.red.withValues(alpha: 0.10),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Total contacts',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 4),
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: total.toDouble()),
                      duration: const Duration(milliseconds: 700),
                      curve: Curves.easeOutCubic,
                      builder: (_, v, __) => Text(
                        '${v.round()}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 44,
                          height: 1.1,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -1,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        _MiniStat(label: 'Today', value: '$today', icon: Icons.today_rounded),
                        const SizedBox(width: 10),
                        _MiniStat(
                            label: 'Saved to phone',
                            value: '$saved',
                            icon: Icons.download_done_rounded),
                      ],
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: onScan,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(54),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16)),
                        ),
                        icon: const Icon(Icons.qr_code_scanner_rounded, size: 24),
                        label: const Text('Scan Now',
                            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  const _MiniStat({required this.label, required this.value, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
        ),
        child: Row(
          children: [
            Icon(icon, size: 20, color: AppColors.red),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(value,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w800)),
                  Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white60, fontSize: 11.5)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String text;
  final int count;
  const _SectionHeader({required this.text, required this.count});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
      child: Row(
        children: [
          Text(text,
              style: const TextStyle(
                  fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: -0.2)),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
            decoration: BoxDecoration(
              color: AppColors.redSoft,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Text('$count',
                style: const TextStyle(
                    color: AppColors.red, fontSize: 12.5, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 24, 32, 48),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 96,
            height: 96,
            decoration: const BoxDecoration(
                color: AppColors.redSoft, shape: BoxShape.circle),
            child: const Icon(Icons.qr_code_scanner_rounded,
                size: 44, color: AppColors.red),
          ),
          const SizedBox(height: 20),
          const Text('No scans yet',
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          const Text(
            'Tap Scan Now and point the camera at a visiting card. Your contacts will show up here.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.muted, height: 1.4),
          ),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  const _DetailRow({required this.icon, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.redSoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 20, color: AppColors.red),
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
                    style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Soft fade + slide-up for the first few list items.
class _FadeSlideIn extends StatelessWidget {
  final int index;
  final Widget child;
  const _FadeSlideIn({super.key, required this.index, required this.child});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 320 + index * 55),
      curve: Curves.easeOutCubic,
      builder: (_, v, c) => Opacity(
        opacity: v,
        child: Transform.translate(offset: Offset(0, (1 - v) * 18), child: c),
      ),
      child: child,
    );
  }
}
