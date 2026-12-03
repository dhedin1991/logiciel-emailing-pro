import 'package:flutter/foundation.dart';
import '../models/contact.dart';
import '../models/email_draft.dart';

/// Transporte une sélection de contacts depuis l'écran Contacts vers
/// l'écran Rédaction lorsqu'on clique "Rédiger" après une sélection.
/// Simple relais en mémoire (consommé une seule fois), cohérent avec
/// l'architecture actuelle qui bascule entre sections sans pile de
/// navigation.
class ComposePrefill {
  ComposePrefill._();
  static final ComposePrefill instance = ComposePrefill._();

  List<Contact>? pendingContacts;

  /// Destinataires et courrier à ouvrir dans le Studio E-mail, consommés une seule fois.
  List<Contact>? pendingStudioContacts;
  String? pendingStudioDocId;

  List<Contact>? consumeStudioContacts() {
    final value = pendingStudioContacts;
    pendingStudioContacts = null;
    return value;
  }

  String? consumeStudioDocId() {
    final value = pendingStudioDocId;
    pendingStudioDocId = null;
    return value;
  }

  /// Augmente quand l'onglet Rédaction redevient actif : l'écran recharge alors ses listes
  /// (modèles, signatures, contacts) sans toucher au message en cours.
  final ValueNotifier<int> activated = ValueNotifier<int>(0);

  /// Fichiers de la bibliothèque à joindre au prochain message, consommés une seule fois.
  List<String>? pendingAttachments;

  List<String>? consumeAttachments() {
    final value = pendingAttachments;
    pendingAttachments = null;
    return value;
  }

  bool get hasPending => pendingContacts != null || pendingDraft != null || pendingAttachments != null;

  /// Brouillon à rouvrir (depuis la page Brouillons), consommé une seule fois.
  EmailDraft? pendingDraft;

  EmailDraft? consumeDraft() {
    final value = pendingDraft;
    pendingDraft = null;
    return value;
  }

  List<Contact>? consume() {
    final value = pendingContacts;
    pendingContacts = null;
    return value;
  }
}
