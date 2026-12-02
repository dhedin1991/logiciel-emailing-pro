import 'studio_doc.dart';

/// Identité visuelle permanente : saisie une fois, appliquée à tous les courriers du Studio.
class StudioBrand {
  String companyName;
  String website;

  /// Pied de page : adresse, mentions légales… (une ligne par information).
  String footerText;
  StudioImage? logo;

  /// Design et couleur proposés d'office aux nouveaux courriers.
  String? designKey;
  int? accentColor;

  StudioBrand({
    this.companyName = '',
    this.website = '',
    this.footerText = '',
    this.logo,
    this.designKey,
    this.accentColor,
  });

  bool get isEmpty => companyName.trim().isEmpty && logo == null && footerText.trim().isEmpty && website.trim().isEmpty;

  Map<String, dynamic> toJson() => {
        'companyName': companyName,
        'website': website,
        'footerText': footerText,
        'logo': logo?.toJson(),
        'designKey': designKey,
        'accentColor': accentColor,
      };

  factory StudioBrand.fromJson(Map<String, dynamic> j) => StudioBrand(
        companyName: (j['companyName'] as String?) ?? '',
        website: (j['website'] as String?) ?? '',
        footerText: (j['footerText'] as String?) ?? '',
        logo: j['logo'] is Map ? StudioImage.fromJson((j['logo'] as Map).cast<String, dynamic>()) : null,
        designKey: j['designKey'] as String?,
        accentColor: j['accentColor'] as int?,
      );
}
