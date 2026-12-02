import 'dart:convert';

int _studioSeq = 0;

/// Identifiant unique : l'heure seule ne suffit pas (l'horloge de Windows est trop lente pour distinguer
/// des blocs créés au même instant), on y ajoute donc un compteur qui ne se répète jamais.
String studioNewId() => '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-${(_studioSeq++).toRadixString(36)}';

/// Types de blocs du Studio E-mail.
enum StudioBlockType { title, text, image, button, callout, divider, spacer }

String studioBlockLabel(StudioBlockType t) {
  switch (t) {
    case StudioBlockType.title:
      return 'Titre';
    case StudioBlockType.text:
      return 'Texte';
    case StudioBlockType.image:
      return 'Image';
    case StudioBlockType.button:
      return 'Bouton';
    case StudioBlockType.callout:
      return 'Encadré';
    case StudioBlockType.divider:
      return 'Séparateur';
    case StudioBlockType.spacer:
      return 'Espace';
  }
}

/// Une image intégrée au message (jamais hébergée : elle voyage dans l'e-mail).
class StudioImage {
  final String id;
  final String name;
  final String mime;
  final String b64;

  const StudioImage({required this.id, required this.name, required this.mime, required this.b64});

  /// Taille approximative des octets d'origine.
  int get approxBytes => (b64.length * 3) ~/ 4;

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'mime': mime, 'b64': b64};

  factory StudioImage.fromJson(Map<String, dynamic> j) => StudioImage(
        id: j['id'] as String,
        name: (j['name'] as String?) ?? 'image',
        mime: (j['mime'] as String?) ?? 'image/png',
        b64: (j['b64'] as String?) ?? '',
      );
}

/// Un bloc : un type et quelques réglages texte (text, align, size, url, label, imageId, alt, width, color).
class StudioBlock {
  final String id;
  final StudioBlockType type;
  final Map<String, String> props;

  StudioBlock({required this.id, required this.type, Map<String, String>? props}) : props = props ?? {};

  String get(String key, [String fallback = '']) => props[key] ?? fallback;

  StudioBlock copy() => StudioBlock(id: id, type: type, props: Map.of(props));

  Map<String, dynamic> toJson() => {'id': id, 'type': type.name, 'props': props};

  factory StudioBlock.fromJson(Map<String, dynamic> j) => StudioBlock(
        id: j['id'] as String,
        type: StudioBlockType.values.firstWhere((t) => t.name == j['type'], orElse: () => StudioBlockType.text),
        props: ((j['props'] as Map?) ?? {}).map((k, v) => MapEntry(k.toString(), v.toString())),
      );
}

/// Polices sûres dans toutes les messageries (pas de police à télécharger).
const studioFonts = <String, String>{
  'Arial': 'Arial,Helvetica,sans-serif',
  'Georgia': 'Georgia,Times New Roman,serif',
  'Verdana': 'Verdana,Geneva,sans-serif',
  'Trebuchet': "'Trebuchet MS',Helvetica,sans-serif",
  'Times': "'Times New Roman',Times,serif",
};

/// Un courrier en cours de création dans le Studio.
class StudioDoc {
  final String id;
  String name;
  String subject;

  /// Texte d'aperçu affiché par la messagerie à côté de l'objet (facultatif).
  String preheader;
  int accentColor;
  int backgroundColor;
  String fontKey;

  /// Design choisi (voir studio_design.dart) ; null = personnalisé.
  String? designKey;

  /// Affiche l'en-tête (logo + nom) et le pied de page de l'identité visuelle.
  bool brandHeader;
  bool brandFooter;
  List<StudioBlock> blocks;
  Map<String, StudioImage> images;
  DateTime savedAt;

  StudioDoc({
    required this.id,
    this.name = 'Nouveau courrier',
    this.subject = '',
    this.preheader = '',
    this.accentColor = 0xFF1D4ED8,
    this.backgroundColor = 0xFFF3F4F6,
    this.fontKey = 'Arial',
    this.designKey,
    this.brandHeader = false,
    this.brandFooter = false,
    List<StudioBlock>? blocks,
    Map<String, StudioImage>? images,
    DateTime? savedAt,
  })  : blocks = blocks ?? [],
        images = images ?? {},
        savedAt = savedAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'subject': subject,
        'preheader': preheader,
        'accentColor': accentColor,
        'backgroundColor': backgroundColor,
        'fontKey': fontKey,
        'designKey': designKey,
        'brandHeader': brandHeader,
        'brandFooter': brandFooter,
        'blocks': blocks.map((b) => b.toJson()).toList(),
        'images': images.values.map((i) => i.toJson()).toList(),
        'savedAt': savedAt.toIso8601String(),
      };

  factory StudioDoc.fromJson(Map<String, dynamic> j) {
    final images = <String, StudioImage>{};
    for (final raw in (j['images'] as List<dynamic>? ?? [])) {
      final img = StudioImage.fromJson(raw as Map<String, dynamic>);
      images[img.id] = img;
    }
    return StudioDoc(
      id: j['id'] as String,
      name: (j['name'] as String?) ?? 'Courrier',
      subject: (j['subject'] as String?) ?? '',
      preheader: (j['preheader'] as String?) ?? '',
      accentColor: (j['accentColor'] as int?) ?? 0xFF1D4ED8,
      backgroundColor: (j['backgroundColor'] as int?) ?? 0xFFF3F4F6,
      fontKey: studioFonts.containsKey(j['fontKey']) ? j['fontKey'] as String : 'Arial',
      designKey: j['designKey'] as String?,
      brandHeader: (j['brandHeader'] as bool?) ?? false,
      brandFooter: (j['brandFooter'] as bool?) ?? false,
      blocks: _uniqueBlocks((j['blocks'] as List<dynamic>? ?? []).map((b) => StudioBlock.fromJson(b as Map<String, dynamic>)).toList()),
      images: images,
      savedAt: DateTime.tryParse((j['savedAt'] as String?) ?? '') ?? DateTime.now(),
    );
  }

  /// Répare les courriers enregistrés par la 1.23.0 où plusieurs blocs partageaient le même identifiant.
  static List<StudioBlock> _uniqueBlocks(List<StudioBlock> blocks) {
    final seen = <String>{};
    return [
      for (final b in blocks)
        seen.add(b.id) ? b : StudioBlock(id: studioNewId(), type: b.type, props: b.props),
    ];
  }

  /// Copie profonde (pour l'annulation et la duplication).
  StudioDoc deepCopy({String? newId, String? newName}) {
    final json = jsonDecode(jsonEncode(toJson())) as Map<String, dynamic>;
    if (newId != null) json['id'] = newId;
    final copy = StudioDoc.fromJson(json);
    if (newName != null) copy.name = newName;
    return copy;
  }
}
