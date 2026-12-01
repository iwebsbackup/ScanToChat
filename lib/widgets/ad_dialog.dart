import 'dart:async';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/app_ad.dart';
import '../theme/app_theme.dart';

class AdDialog extends StatefulWidget {
  final AppAd ad;

  const AdDialog({super.key, required this.ad});

  @override
  State<AdDialog> createState() => _AdDialogState();
}

class _AdDialogState extends State<AdDialog> with SingleTickerProviderStateMixin {
  late int _secondsLeft;
  Timer? _timer;
  late final AnimationController _animCtrl;
  late final Animation<double> _scaleAnim;

  bool get _canClose => _secondsLeft <= 0;

  @override
  void initState() {
    super.initState();
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
    );
    _scaleAnim = CurvedAnimation(
      parent: _animCtrl,
      curve: Curves.elasticOut,
    );

    _secondsLeft = widget.ad.skipSeconds;
    if (_secondsLeft <= 0) {
      _secondsLeft = 0;
      _animCtrl.forward();
      return;
    }
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      if (_secondsLeft > 1) {
        setState(() => _secondsLeft--);
      } else {
        setState(() => _secondsLeft = 0);
        _animCtrl.forward();
        timer.cancel();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _animCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleRedirect() async {
    final raw = widget.ad.redirectUrl.trim();
    if (raw.isEmpty) return;
    try {
      final uri = Uri.parse(raw);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (e) {
      debugPrint('Ad redirect error: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final ad = widget.ad;
    final hasImage = ad.imageUrl.isNotEmpty;
    final hasLink = ad.redirectUrl.isNotEmpty;
    final top = MediaQuery.of(context).padding.top;
    final bottom = MediaQuery.of(context).padding.bottom;

    return PopScope(
      canPop: _canClose,
      child: Dialog.fullscreen(
        backgroundColor: Colors.white,
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // ── Image: takes all free space ──
                Expanded(
                  child: GestureDetector(
                    onTap: hasLink ? _handleRedirect : null,
                    child: hasImage
                        ? Image.network(
                            ad.imageUrl,
                            fit: BoxFit.cover,
                            loadingBuilder: (context, child, progress) {
                              if (progress == null) return child;
                              return Container(
                                color: Colors.grey.shade100,
                                child: const Center(
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: AppColors.red,
                                  ),
                                ),
                              );
                            },
                            errorBuilder: (_, _, _) => Container(
                              color: Colors.grey.shade200,
                              child: const Center(
                                child: Icon(
                                  Icons.broken_image_outlined,
                                  size: 48,
                                  color: Colors.grey,
                                ),
                              ),
                            ),
                          )
                        : Container(color: AppColors.black),
                  ),
                ),

                // ── Title, description, button ──
                Padding(
                  padding: EdgeInsets.fromLTRB(22, 20, 22, 20 + bottom),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (ad.title.isNotEmpty)
                        Text(
                          ad.title,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            color: AppColors.black,
                            height: 1.25,
                          ),
                        ),
                      if (ad.description.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          ad.description,
                          style: const TextStyle(
                            fontSize: 15,
                            color: Colors.black87,
                            height: 1.4,
                          ),
                        ),
                      ],
                      if (hasLink) ...[
                        const SizedBox(height: 20),
                        SizedBox(
                          height: 52,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.red,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: _handleRedirect,
                            icon: const Icon(Icons.open_in_new, size: 18),
                            label: const Text(
                              'Learn More',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),

            // ── AD badge, top-left ──
            Positioned(
              top: top + 14,
              left: 16,
              child: Container(
                height: 24,
                padding: const EdgeInsets.symmetric(horizontal: 9),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  'AD',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ),

            // ── Countdown / Close: same 36px circle, same spot ──
            Positioned(
              top: top + 8,
              right: 16,
              child: SizedBox(
                width: 36,
                height: 36,
                child: _canClose
                    ? ScaleTransition(
                        scale: _scaleAnim,
                        child: Material(
                          color: Colors.black.withValues(alpha: 0.65),
                          shape: const CircleBorder(
                            side: BorderSide(color: Colors.white, width: 1.5),
                          ),
                          child: InkWell(
                            onTap: () => Navigator.of(context).pop(),
                            customBorder: const CircleBorder(),
                            child: const Center(
                              child: Icon(Icons.close,
                                  color: Colors.white, size: 20),
                            ),
                          ),
                        ),
                      )
                    : Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.65),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white54, width: 1.5),
                        ),
                        child: Text(
                          '$_secondsLeft',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}