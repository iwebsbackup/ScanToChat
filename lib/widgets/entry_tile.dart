import 'package:flutter/material.dart';
import '../models/contact_entry.dart';
import '../theme/app_theme.dart';

enum EntryAction { view, edit, delete }

String formatEntryTime(DateTime t) {
  final h = t.hour.toString().padLeft(2, '0');
  final m = t.minute.toString().padLeft(2, '0');
  return '${t.day}/${t.month}/${t.year} · $h:$m';
}

class EntryTile extends StatelessWidget {
  final ContactEntry entry;
  final VoidCallback onTap; // Opens WhatsApp chat
  final void Function(EntryAction action) onAction;

  const EntryTile({
    super.key,
    required this.entry,
    required this.onTap,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final hasName = entry.name != null && entry.name!.isNotEmpty;
    final hasEmail = entry.email != null && entry.email!.isNotEmpty;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.line),
        boxShadow: kSoftShadow,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 4, 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Avatar(name: hasName ? entry.name! : null),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Number is always the highlight.
                      Text(
                        entry.display,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16.5,
                          letterSpacing: -0.1,
                        ),
                      ),
                      if (hasName) ...[
                        const SizedBox(height: 3),
                        _Line(icon: Icons.person_outline_rounded, text: entry.name!),
                      ],
                      if (hasEmail) ...[
                        const SizedBox(height: 2),
                        _Line(icon: Icons.mail_outline_rounded, text: entry.email!),
                      ],
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.schedule_rounded,
                                  size: 13, color: AppColors.muted),
                              const SizedBox(width: 4),
                              Text(
                                formatEntryTime(entry.scannedAt),
                                style: const TextStyle(
                                    fontSize: 12, color: AppColors.muted),
                              ),
                            ],
                          ),
                          if (entry.savedToPhone) const _SavedChip(),
                        ],
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<EntryAction>(
                  tooltip: 'More',
                  icon: const Icon(Icons.more_vert_rounded, color: AppColors.muted),
                  onSelected: onAction,
                  itemBuilder: (context) => const [
                    PopupMenuItem(
                      value: EntryAction.view,
                      child: _MenuRow(icon: Icons.visibility_outlined, label: 'View'),
                    ),
                    PopupMenuItem(
                      value: EntryAction.edit,
                      child: _MenuRow(icon: Icons.edit_outlined, label: 'Edit'),
                    ),
                    PopupMenuItem(
                      value: EntryAction.delete,
                      child: _MenuRow(
                        icon: Icons.delete_outline_rounded,
                        label: 'Delete',
                        color: AppColors.red,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  final String? name;
  const _Avatar({this.name});

  @override
  Widget build(BuildContext context) {
    final letter = (name != null && name!.trim().isNotEmpty)
        ? name!.trim()[0].toUpperCase()
        : null;
    return Container(
      width: 46,
      height: 46,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.red, AppColors.redDark],
        ),
      ),
      alignment: Alignment.center,
      child: letter != null
          ? Text(letter,
              style: const TextStyle(
                  color: Colors.white, fontSize: 19, fontWeight: FontWeight.w700))
          : const Icon(Icons.chat_bubble_rounded, color: Colors.white, size: 21),
    );
  }
}

class _Line extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Line({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 15, color: AppColors.muted),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13.5, color: AppColors.ink2),
          ),
        ),
      ],
    );
  }
}

class _SavedChip extends StatelessWidget {
  const _SavedChip();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.greenSoft,
        borderRadius: BorderRadius.circular(99),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.check_circle_rounded, size: 12, color: AppColors.green),
          SizedBox(width: 4),
          Text('Saved',
              style: TextStyle(
                  fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.green)),
        ],
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color? color;
  const _MenuRow({required this.icon, required this.label, this.color});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 20, color: color ?? AppColors.ink2),
        const SizedBox(width: 12),
        Text(label, style: TextStyle(color: color)),
      ],
    );
  }
}
