import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'app_dirs.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';
import '../models/contact.dart';
import '../models/message_template.dart';
import '../models/signature.dart';
import 'contact_storage.dart';
import 'template_storage.dart';
import 'signature_storage.dart';
import '../models/contact_list.dart';
import '../models/email_account.dart';
import '../models/snippet.dart';
import 'account_storage.dart';
import 'note_storage.dart';
import 'studio_storage.dart';
import '../models/studio_doc.dart';
import 'backup_crypto.dart';
import 'contact_list_storage.dart';
import 'snippet_storage.dart';
import 'sync_engine.dart';
import 'log_service.dart';

/// Synchronise contacts, listes de contacts, modèles, signatures et textes courts
/// entre Windows et Android via Supabase (gratuit), par fusion : ce qui est ajouté,
/// modifié ou supprimé sur un appareil est repris sur l'autre.
/// Les comptes d'envoi ne sont synchronisés que si l'option est activée, et
/// toujours CHIFFRÉS (AES-256, clé dérivée du code de synchronisation) : le
/// serveur ne peut pas les lire.
/// Traduit une exception technique (souvent illisible pour un utilisateur
/// non technique) en message clair. Les détails techniques bruts restent
/// disponibles via `error.toString()` pour les logs si besoin, mais ne
/// doivent jamais s'afficher tels quels à l'écran.
String friendlySyncError(Object error) {
  final message = error.toString();
  if (message.contains('SocketException') || message.contains('Failed host lookup')) {
    return 'Pas de connexion Internet, ou le serveur Supabase est introuvable (vérifiez votre réseau ou vos données mobiles).';
  }
  if (message.contains('TimeoutException')) {
    return 'Le serveur met trop de temps à répondre (connexion lente ou instable).';
  }
  if (message.contains('401') || message.contains('403')) {
    return 'Accès refusé par le serveur — la configuration de synchronisation doit être vérifiée.';
  }
  return 'Une erreur est survenue pendant la synchronisation. Réessayez dans quelques instants.';
}

/// Exécute un appel réseau avec plusieurs tentatives automatiques avant
/// d'abandonner. Corrige un problème connu sur Android : une résolution
/// DNS qui échoue ponctuellement au moment précis de l'appel (le
/// navigateur du téléphone réessaie automatiquement dans ce cas, ce que
/// Dart ne fait pas par défaut).
Future<T> _withRetry<T>(Future<T> Function() action, {int attempts = 3}) async {
  Object? lastError;
  for (var i = 0; i < attempts; i++) {
    try {
      return await action();
    } catch (e) {
      lastError = e;
      final isNetworkError = e.toString().contains('SocketException') ||
          e.toString().contains('Failed host lookup') ||
          e.toString().contains('TimeoutException');
      // On ne réessaie que les erreurs réseau transitoires — une vraie
      // erreur de configuration (ex : 401) ne se corrigera pas en réessayant.
      if (!isNetworkError || i == attempts - 1) rethrow;
      await Future.delayed(Duration(milliseconds: 500 * (i + 1)));
    }
  }
  throw lastError!;
}

class SyncService {
  static const _supabaseUrl = 'https://dgpdmiqobgrcszmjyuhi.supabase.co';
  static const _apiKey = 'sb_publishable_LCSAjO9CVdMIQ-hx0OlGZA_Z4bndveU';

  final _secureStorage = const FlutterSecureStorage();
  final _uuid = const Uuid();

  final _contactStorage = ContactStorage();
  final _templateStorage = TemplateStorage();
  final _signatureStorage = SignatureStorage();

  /// Le "code de synchronisation" : identifiant privé qui relie vos
  /// appareils entre eux. À entrer sur votre autre appareil pour lier
  /// les deux. Ne pas partager : quiconque le connaît peut lire/écrire
  /// vos contacts, modèles et signatures synchronisés.
  Future<String> getOrCreateSyncCode() async {
    var code = await _secureStorage.read(key: 'sync_code');
    if (code == null || code.isEmpty) {
      code = _uuid.v4();
      await _secureStorage.write(key: 'sync_code', value: code);
    }
    return code;
  }

  Future<void> setSyncCode(String code) async {
    await _secureStorage.write(key: 'sync_code', value: code.trim());
    // Nouveau lien : on repart d'une réunion des données (aucune suppression déduite).
    try {
      final f = await _baseFile();
      if (await f.exists()) await f.delete();
    } catch (_) {}
    await _secureStorage.delete(key: 'sync_enabled');
  }

  // ---------- Synchronisation complète par fusion ----------

  static bool _syncing = false;

  Future<File> _baseFile() async {
    final dir = await getApplicationSupportDirectory();
    if (!await dir.exists()) await dir.create(recursive: true);
    return File('${dir.path}${Platform.pathSeparator}sync_base.json');
  }

  Future<Map<String, dynamic>> _readBase() async {
    try {
      final f = await _baseFile();
      if (!await f.exists()) return {};
      return jsonDecode(await f.readAsString()) as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  Future<void> _writeBase(Map<String, dynamic> all) async {
    final f = await _baseFile();
    await f.writeAsString(jsonEncode(all), flush: true);
  }

  Future<bool> isAutoSyncEnabled() async => (await _secureStorage.read(key: 'sync_auto')) != 'false';
  Future<void> setAutoSync(bool v) => _secureStorage.write(key: 'sync_auto', value: v ? 'true' : 'false');
  // Activée par défaut : les comptes d'envoi suivent l'utilisateur d'un appareil à l'autre
  // (chiffrés), sauf s'il a lui-même désactivé l'option.
  Future<bool> isAccountSyncEnabled() async => (await _secureStorage.read(key: 'sync_accounts')) != 'false';
  Future<void> setAccountSync(bool v) => _secureStorage.write(key: 'sync_accounts', value: v ? 'true' : 'false');
  Future<bool> hasSyncedBefore() async => (await _secureStorage.read(key: 'sync_enabled')) == 'true';

  Future<DateTime?> lastSyncAt() async {
    final raw = await _secureStorage.read(key: 'last_sync_at');
    return raw == null ? null : DateTime.tryParse(raw);
  }

  List<_SyncCollection> _collections(bool includeAccounts) {
    String idOf(Map<String, dynamic> m) => m['id'] as String;
    return [
      _SyncCollection(
        type: 'contacts',
        label: 'Contacts',
        load: () async => (await _contactStorage.loadContacts()).map((e) => e.toJson()).toList(),
        save: (items) => _contactStorage.saveContacts(items.map(Contact.fromJson).toList()),
        idOf: idOf,
      ),
      _SyncCollection(
        type: 'contactLists',
        label: 'Listes de contacts',
        load: () async => (await ContactListStorage().loadAll()).map((e) => e.toJson()).toList(),
        save: (items) => ContactListStorage().saveAll(items.map(ContactList.fromJson).toList()),
        idOf: idOf,
      ),
      _SyncCollection(
        type: 'templates',
        label: 'Modèles',
        load: () async => (await _templateStorage.loadTemplates()).map((e) => e.toJson()).toList(),
        save: (items) => _templateStorage.saveTemplates(items.map(MessageTemplate.fromJson).toList()),
        idOf: idOf,
      ),
      _SyncCollection(
        type: 'signatures',
        label: 'Signatures',
        load: () async => (await _signatureStorage.loadSignatures()).map((e) => e.toJson()).toList(),
        save: (items) => _signatureStorage.saveSignatures(items.map(Signature.fromJson).toList()),
        idOf: idOf,
      ),
      _SyncCollection(
        type: 'snippets',
        label: 'Textes courts',
        load: () async => (await SnippetStorage().loadSnippets()).map((e) => e.toJson()).toList(),
        save: (items) => SnippetStorage().saveSnippets(items.map(Snippet.fromJson).toList()),
        idOf: idOf,
      ),
      _SyncCollection(
        type: 'notes',
        label: 'Bloc-notes',
        load: () async => (await NoteStorage().loadAll()).map((e) => e.toJson()).toList(),
        save: (items) => NoteStorage().saveAll(items.map(Note.fromJson).toList()),
        idOf: idOf,
      ),
      _SyncCollection(
        type: 'studioDocs',
        label: 'Studio E-mail',
        load: () async => (await StudioStorage().loadAll()).map((e) => e.toJson()).toList(),
        save: (items) => StudioStorage().saveAll(items.map(StudioDoc.fromJson).toList()),
        idOf: idOf,
      ),
      if (includeAccounts)
        _SyncCollection(
          type: 'accounts',
          label: 'Comptes d\'envoi',
          load: () async => (await AccountStorage().loadAccounts()).map((e) => e.toJson()).toList(),
          save: (items) => AccountStorage().saveAccounts(items.map(EmailAccount.fromJson).toList()),
          idOf: (m) => (m['email'] as String).toLowerCase(),
          // Le jeton d'accès change toutes les heures : on ne le synchronise pas
          // (chaque appareil renouvelle le sien à partir du jeton de renouvellement).
          normalize: (m) => Map<String, dynamic>.from(m)
            ..remove('accessToken')
            ..remove('accessTokenExpiry'),
          encrypted: true,
        ),
    ];
  }

  Future<List<Map<String, dynamic>>?> _pullList(_SyncCollection c) async {
    final raw = await _pull(c.type);
    if (raw == null) return null;
    dynamic data = raw;
    if (raw is Map && raw['format'] == 'emailingpro-backup') {
      final code = await getOrCreateSyncCode();
      data = jsonDecode(await BackupCrypto.decryptSync(jsonEncode(raw), code));
    }
    if (data is! List) return null;
    return data.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  bool _sameHashes(Map<String, String> a, Map<String, String> b) {
    if (a.length != b.length) return false;
    for (final e in a.entries) {
      if (b[e.key] != e.value) return false;
    }
    return true;
  }

  /// Synchronise tout par fusion : récupère ce qui est nouveau ailleurs, envoie ce qui
  /// est nouveau ici, applique les suppressions dans les deux sens.
  Future<SyncReport> syncNow({bool? includeAccounts}) async {
    final report = SyncReport();
    if (_syncing) {
      report.warnings.add('Une synchronisation est déjà en cours.');
      return report;
    }
    _syncing = true;
    try {
      final withAccounts = includeAccounts ?? await isAccountSyncEnabled();
      final code = await getOrCreateSyncCode();
      final base = await _readBase();
      var anySuccess = false;
      final contactIdRemap = <String, String>{};

      for (final c in _collections(withAccounts)) {
        try {
          var local = await c.load();
          var remote = await _pullList(c);
          var forceSave = false;
          if (c.type == 'contactLists' && contactIdRemap.isNotEmpty) {
            // des contacts en double ont été fusionnés : les listes pointent vers le contact conservé
            local = remapListContactIds(local, contactIdRemap);
            if (remote != null) remote = remapListContactIds(remote, contactIdRemap);
            forceSave = true;
          }
          final baseMap = (base[c.type] as Map?)?.map((k, v) => MapEntry('$k', '$v'));
          final out = SyncMerge.merge(
            local: local,
            remote: remote,
            base: baseMap,
            idOf: c.idOf,
            normalize: c.normalize,
          );
          if (out.warning != null) {
            report.warnings.add('${c.label} : ${out.warning}');
            continue;
          }
          var items = out.items;
          if (c.type == 'contacts') {
            final dd = dedupeContactsByEmail(items);
            if (dd.idMap.isNotEmpty) {
              items = dd.items;
              contactIdRemap.addAll(dd.idMap);
              forceSave = true;
            }
          }
          if (out.changedLocal || forceSave) await c.save(items);

          final merged = SyncMerge.baseOf(items, c.idOf, normalize: c.normalize);
          final remoteHashes = remote == null
              ? null
              : SyncMerge.baseOf(remote, c.idOf, normalize: c.normalize);
          final needPush = remoteHashes == null || !_sameHashes(remoteHashes, merged);
          if (needPush) {
            final list = items.map((e) => c.normalize == null ? e : c.normalize!(e)).toList();
            dynamic payload = list;
            if (c.encrypted) {
              payload = jsonDecode(await BackupCrypto.encryptSync(jsonEncode(list), code));
            }
            await _push(c.type, payload);
          }
          base[c.type] = merged;
          anySuccess = true;

          final parts = <String>[];
          if (out.added > 0) parts.add('${out.added} reçu(s)');
          if (out.updated > 0) parts.add('${out.updated} mis à jour');
          if (out.removed > 0) parts.add('${out.removed} supprimé(s)');
          if (needPush) parts.add('envoyé');
          report.lines.add('${c.label} : ${parts.isEmpty ? 'à jour (${items.length})' : parts.join(', ')}');
        } catch (e) {
          report.errors.add('${c.label} : ${friendlySyncError(e)}');
          await LogService().log('Synchro (${c.type}) : échec : $e');
        }
      }

      await _writeBase(base);
      if (anySuccess) {
        final now = DateTime.now().toIso8601String();
        await _secureStorage.write(key: 'sync_enabled', value: 'true');
        await _secureStorage.write(key: 'last_sync_at', value: now);
        await _secureStorage.write(key: 'last_backup_at', value: now);
        await _secureStorage.write(key: 'last_pulled_at', value: now);
      }
      await LogService().log('Synchro complète : ${report.lines.length} catégorie(s) traitée(s), '
          '${report.warnings.length} avertissement(s), ${report.errors.length} erreur(s)');
    } finally {
      _syncing = false;
    }
    return report;
  }

  /// Appelée régulièrement par l'application : ne fait rien tant que la synchro
  /// complète n'a pas été lancée une première fois, ou si elle est désactivée.
  Future<SyncReport?> autoSync() async {
    if (!await hasSyncedBefore() || !await isAutoSyncEnabled()) return null;
    return syncNow();
  }

  Future<void> _push(String dataType, dynamic payload) async {
    final syncCode = await getOrCreateSyncCode();
    final response = await _withRetry(() => http.post(
          Uri.parse('$_supabaseUrl/rest/v1/sync_blobs'),
          headers: {
            'apikey': _apiKey,
            'Authorization': 'Bearer $_apiKey',
            'x-sync-id': syncCode,
            'Content-Type': 'application/json',
            'Prefer': 'resolution=merge-duplicates',
          },
          body: jsonEncode({
            'sync_id': syncCode,
            'data_type': dataType,
            'payload': payload,
          }),
        ));
    if (response.statusCode >= 300) {
      throw Exception('Échec de l\'envoi ($dataType) : ${response.body}');
    }
  }

  Future<dynamic> _pull(String dataType) async {
    final syncCode = await getOrCreateSyncCode();
    final response = await _withRetry(() => http.get(
          Uri.parse('$_supabaseUrl/rest/v1/sync_blobs'
              '?sync_id=eq.$syncCode&data_type=eq.$dataType&select=payload'),
          headers: {
            'apikey': _apiKey,
            'Authorization': 'Bearer $_apiKey',
            'x-sync-id': syncCode,
          },
        ));
    if (response.statusCode >= 300) {
      throw Exception('Échec de la récupération ($dataType) : ${response.body}');
    }
    final list = jsonDecode(response.body) as List<dynamic>;
    if (list.isEmpty) return null;
    return (list.first as Map<String, dynamic>)['payload'];
  }

  /// Envoie contacts, modèles et signatures de cet appareil vers le cloud
  /// (écrase ce qui s'y trouvait pour ces catégories).
  /// Vérifie que le projet Supabase est joignable et correctement
  /// configuré (utilisé par le centre de diagnostic). Retourne un message
  /// clair pour l'utilisateur plutôt qu'une exception technique brute.
  Future<String?> testConnection() async {
    try {
      final response = await _withRetry(() => http
          .get(
            Uri.parse('$_supabaseUrl/rest/v1/'),
            headers: {'apikey': _apiKey},
          )
          .timeout(const Duration(seconds: 8)));
      if (response.statusCode >= 200 && response.statusCode < 500) {
        return null; // joignable (même un 401/404 prouve que le serveur répond)
      }
      return 'Le serveur a répondu avec une erreur (code ${response.statusCode}).';
    } catch (e) {
      return friendlySyncError(e);
    }
  }

  Future<void> pushAll() async {
    final contacts = await _contactStorage.loadContacts();
    final templates = await _templateStorage.loadTemplates();
    final signatures = await _signatureStorage.loadSignatures();

    await _push('contacts', contacts.map((c) => c.toJson()).toList());
    await _push('templates', templates.map((t) => t.toJson()).toList());
    await _push('signatures', signatures.map((s) => s.toJson()).toList());
    final lists = await ContactListStorage().loadAll();
    final snippets = await SnippetStorage().loadSnippets();
    await _push('contactLists', lists.map((l) => l.toJson()).toList());
    await _push('snippets', snippets.map((x) => x.toJson()).toList());
    await _secureStorage.write(key: 'last_backup_at', value: DateTime.now().toIso8601String());
    // Après un envoi, ce qui est sur le cloud correspond exactement à cet
    // appareil : on marque donc aussi ce moment comme "dernière récupération"
    // pour que la détection de conflit reste cohérente.
    await _secureStorage.write(key: 'last_pulled_at', value: DateTime.now().toIso8601String());
    await LogService().log('Synchro : envoyé vers le cloud (${contacts.length} contacts, ${lists.length} listes, ${templates.length} modèles, ${signatures.length} signatures, ${snippets.length} textes courts)');
  }

  /// Date/heure de la dernière modification connue sur le cloud, tous
  /// types de données confondus (utilisé pour détecter un conflit avant
  /// d'écraser avec "Envoyer vers le cloud").
  Future<DateTime?> remoteUpdatedAt() async {
    final syncCode = await getOrCreateSyncCode();
    try {
      final response = await _withRetry(() => http
          .get(
            Uri.parse('$_supabaseUrl/rest/v1/sync_blobs'
                '?sync_id=eq.$syncCode&select=updated_at&order=updated_at.desc&limit=1'),
            headers: {'apikey': _apiKey, 'Authorization': 'Bearer $_apiKey', 'x-sync-id': syncCode},
          )
          .timeout(const Duration(seconds: 8)));
      if (response.statusCode != 200) return null;
      final list = jsonDecode(response.body) as List<dynamic>;
      if (list.isEmpty) return null;
      return DateTime.tryParse(list.first['updated_at'] as String);
    } catch (_) {
      return null; // best-effort : une vérification impossible ne doit pas bloquer l'envoi
    }
  }

  Future<DateTime?> lastPulledAt() async {
    final raw = await _secureStorage.read(key: 'last_pulled_at');
    if (raw == null) return null;
    return DateTime.tryParse(raw);
  }

  Future<DateTime?> lastBackupAt() async {
    final raw = await _secureStorage.read(key: 'last_backup_at');
    if (raw == null) return null;
    return DateTime.tryParse(raw);
  }

  Future<int> reminderFrequencyDays() async {
    final raw = await _secureStorage.read(key: 'backup_reminder_days');
    return int.tryParse(raw ?? '') ?? 7;
  }

  Future<void> setReminderFrequencyDays(int days) async {
    await _secureStorage.write(key: 'backup_reminder_days', value: days.toString());
  }

  /// Récupère contacts, modèles et signatures depuis le cloud et
  /// REMPLACE les données de cet appareil (à utiliser sur un nouvel
  /// appareil, ou pour revenir à la dernière version envoyée).
  Future<void> pullAll() async {
    final contactsRaw = await _pull('contacts');
    final templatesRaw = await _pull('templates');
    final signaturesRaw = await _pull('signatures');
    final listsRaw = await _pull('contactLists');
    final snippetsRaw = await _pull('snippets');

    if (contactsRaw != null) {
      final contacts = (contactsRaw as List<dynamic>)
          .map((e) => Contact.fromJson(e as Map<String, dynamic>))
          .toList();
      await _contactStorage.saveContacts(contacts);
    }
    if (templatesRaw != null) {
      final templates = (templatesRaw as List<dynamic>)
          .map((e) => MessageTemplate.fromJson(e as Map<String, dynamic>))
          .toList();
      await _templateStorage.saveTemplates(templates);
    }
    if (signaturesRaw != null) {
      final signatures = (signaturesRaw as List<dynamic>)
          .map((e) => Signature.fromJson(e as Map<String, dynamic>))
          .toList();
      await _signatureStorage.saveSignatures(signatures);
    }
    if (listsRaw != null) {
      final lists = (listsRaw as List<dynamic>)
          .map((e) => ContactList.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      await ContactListStorage().saveAll(lists);
    }
    if (snippetsRaw != null) {
      final snippets = (snippetsRaw as List<dynamic>)
          .map((e) => Snippet.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      await SnippetStorage().saveSnippets(snippets);
    }
    await _secureStorage.write(key: 'last_pulled_at', value: DateTime.now().toIso8601String());
    await LogService().log('Synchro : récupéré depuis le cloud');
  }
}

class _SyncCollection {
  final String type;
  final String label;
  final Future<List<Map<String, dynamic>>> Function() load;
  final Future<void> Function(List<Map<String, dynamic>> items) save;
  final String Function(Map<String, dynamic>) idOf;
  final Map<String, dynamic> Function(Map<String, dynamic>)? normalize;
  final bool encrypted;

  _SyncCollection({
    required this.type,
    required this.label,
    required this.load,
    required this.save,
    required this.idOf,
    this.normalize,
    this.encrypted = false,
  });
}

/// Compte rendu d'une synchronisation, lisible par l'utilisateur.
class SyncReport {
  final List<String> lines = [];
  final List<String> warnings = [];
  final List<String> errors = [];

  bool get ok => errors.isEmpty && warnings.isEmpty;

  String get summary => [
        ...lines,
        ...warnings.map((w) => '⚠ $w'),
        ...errors.map((e) => '✗ $e'),
      ].join('\n');
}
