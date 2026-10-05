import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';

/// Enregistre des octets via la boîte « Enregistrer sous » (Windows et Android).
/// Retourne le chemin choisi, ou null si l'utilisateur annule.
Future<String?> saveBytesWithPicker({
  required String dialogTitle,
  required String fileName,
  required Uint8List bytes,
  required List<String> allowedExtensions,
}) async {
  final path = await FilePicker.platform.saveFile(
    dialogTitle: dialogTitle,
    fileName: fileName,
    type: FileType.custom,
    allowedExtensions: allowedExtensions,
    bytes: bytes,
  );
  if (path == null) return null;
  // Sous Windows, le sélecteur ne fait que choisir l'emplacement : on écrit le fichier.
  try {
    final file = File(path);
    if (!await file.exists() || await file.length() == 0) {
      await file.writeAsBytes(bytes, flush: true);
    }
  } catch (_) {}
  return path;
}
