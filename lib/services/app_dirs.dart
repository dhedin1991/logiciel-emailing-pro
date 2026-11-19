import 'dart:io';
import 'package:path_provider/path_provider.dart' as pp;

/// Dossier privé de l'application (là où sont tous les fichiers de données).
///
/// Sur Android, le composant « path_provider » récent passe par une couche Java (JNI) qui échoue dans
/// l'application compilée (« ClassNotFoundException Landroid/content/Context; ») : tout ce qui lisait un
/// fichier (historique, statistiques, tableau de bord…) restait vide. Ici on calcule directement le même
/// dossier, sans cette couche. En cas de doute, on retombe sur path_provider.
Directory? _cached;

Future<Directory> getApplicationSupportDirectory() async {
  final cached = _cached;
  if (cached != null) return cached;
  if (Platform.isAndroid) {
    final direct = await _androidFilesDir();
    if (direct != null) return _cached = direct;
  }
  return _cached = await pp.getApplicationSupportDirectory();
}

/// /data/user/0/<paquet>/files : c'est exactement le dossier que renvoie path_provider sur Android.
Future<Directory?> _androidFilesDir() async {
  try {
    final raw = await File('/proc/self/cmdline').readAsBytes();
    final end = raw.indexOf(0);
    final name = String.fromCharCodes(end < 0 ? raw : raw.sublist(0, end)).trim();
    // Un service en arrière-plan porte le nom « paquet:service » : on garde le paquet.
    final pkg = name.split(':').first;
    if (!RegExp(r'^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+$').hasMatch(pkg)) return null;
    for (final base in ['/data/user/0', '/data/data']) {
      final dir = Directory('$base/$pkg/files');
      if (await dir.exists()) return dir;
    }
  } catch (_) {}
  return null;
}
