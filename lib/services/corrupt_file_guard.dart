import 'dart:io';
import 'log_service.dart';

/// Quand un fichier de données est illisible, on garde une copie à côté avant que
/// la prochaine sauvegarde ne l'écrase par une version vide, et on note l'incident
/// dans le journal. Ne lève jamais d'exception.
Future<void> quarantineCorruptFile(File file, Object error) async {
  try {
    if (!await file.exists()) return;
    final stamp = DateTime.now().millisecondsSinceEpoch;
    await file.copy('${file.path}.illisible-$stamp');
    final name = file.uri.pathSegments.isEmpty ? file.path : file.uri.pathSegments.last;
    await LogService().log('Fichier illisible « $name » (copie conservée) : $error');
  } catch (_) {
    // Copie impossible : rien de plus à faire ici.
  }
}
