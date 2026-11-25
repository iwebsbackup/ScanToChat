import 'dart:io';

import 'package:flutter/material.dart';
import '../services/card_parser.dart';
import '../widgets/live_scanner.dart';

/// Full-screen scanner. Camera runs only while this screen is open.
class ScanScreen extends StatelessWidget {
  final void Function(CardInfo info, File? photo) onDetected;
  final bool Function(CardInfo info)? canCapture;

  const ScanScreen({super.key, required this.onDetected, this.canCapture});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Scan card')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: LiveScanner(onDetected: onDetected, canCapture: canCapture),
        ),
      ),
    );
  }
}