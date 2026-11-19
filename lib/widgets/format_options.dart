import 'dart:io';
import 'package:flutter/material.dart';
import '../services/send_settings.dart';

/// Réglages de mise en forme du message, modifiables à tout moment (comme un thème) :
/// gras permanent ou manuel, et espacement des lignes (serré, normal, aéré).
/// La signature n'est jamais touchée.
class FormatOptions extends StatelessWidget {
  final bool compact;
  const FormatOptions({super.key, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final cfg = SendSettings.instance;
    return AnimatedBuilder(
      animation: cfg,
      builder: (context, _) {
        final bold = SegmentedButton<bool>(
          showSelectedIcon: false,
          style: compact ? const ButtonStyle(visualDensity: VisualDensity.compact) : null,
          segments: const [
            ButtonSegment(value: true, label: Text('Gras permanent'), icon: Icon(Icons.format_bold)),
            ButtonSegment(value: false, label: Text('Gras manuel')),
          ],
          selected: {cfg.boldBody},
          onSelectionChanged: (v) {
            cfg.boldBody = v.first;
            cfg.save();
          },
        );
        final spacing = SegmentedButton<int>(
          showSelectedIcon: false,
          style: compact ? const ButtonStyle(visualDensity: VisualDensity.compact) : null,
          segments: const [
            ButtonSegment(value: 0, label: Text('Serré'), icon: Icon(Icons.format_line_spacing)),
            ButtonSegment(value: 1, label: Text('Normal')),
            ButtonSegment(value: 2, label: Text('Aéré')),
          ],
          selected: {cfg.lineSpacing},
          onSelectionChanged: (v) {
            cfg.lineSpacing = v.first;
            cfg.save();
          },
        );
        final onAndroid = Platform.isAndroid;
        if (compact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [if (!onAndroid) bold, spacing]),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (onAndroid) ...[
              Text('Gras', style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 4),
              Text(
                'Sur Android, le texte du message part toujours en gras. La signature reste telle quelle.',
                style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600),
              ),
            ] else ...[
            Text('Gras', style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 4),
            Text(
              'Permanent : tout le texte du message part en gras. Manuel : vous mettez en gras vous-même ce que vous voulez. '
              'S\'applique aux envois simples, en masse, programmés et aux tests. La signature reste telle quelle.',
              style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600),
            ),
            const SizedBox(height: 8),
            bold,
            ],
            const SizedBox(height: 16),
            Text('Espacement des lignes', style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 4),
            Text(
              'Distance entre les lignes du message reçu. « Serré » colle les lignes comme un simple retour à la ligne.',
              style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600),
            ),
            const SizedBox(height: 8),
            spacing,
          ],
        );
      },
    );
  }
}
