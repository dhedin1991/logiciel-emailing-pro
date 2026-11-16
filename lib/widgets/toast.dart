import 'package:flutter/material.dart';

/// Notification discrète : en bas à droite sur grand écran, en bas sur téléphone.
void showToast(BuildContext context, String message, {bool error = false}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final width = MediaQuery.of(context).size.width;
  final wide = width >= 800;
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: Row(
        children: [
          Icon(error ? Icons.error_outline : Icons.check_circle_outline, color: Colors.white, size: 18),
          const SizedBox(width: 10),
          Expanded(child: Text(message)),
        ],
      ),
      backgroundColor: error ? const Color(0xFFB3261E) : const Color(0xFF1B7F5F),
      behavior: SnackBarBehavior.floating,
      margin: wide ? EdgeInsets.only(left: width - 420, right: 16, bottom: 40) : const EdgeInsets.fromLTRB(12, 0, 12, 12),
      duration: const Duration(seconds: 5),
    ),
  );
}
