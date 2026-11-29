import 'package:flutter/material.dart';
import '../widgets/settings_card.dart';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import '../services/sync_service.dart';
import '../services/local_backup_service.dart';
import '../services/local_wifi_sync_service.dart';

class SyncScreen extends StatefulWidget {
  const SyncScreen({super.key});

  @override
  State<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends State<SyncScreen> {
  final _syncService = SyncService();
  final _codeInputController = TextEditingController();
  String _syncCode = '';
  bool _loading = true;
  bool _busy = false;
  String? _statusMessage;
  bool _statusIsError = false;
  DateTime? _lastBackupAt;
  int _reminderDays = 7;
  final _localBackupService = LocalBackupService();
  bool _creatingBackup = false;
  String? _backupFolder;

  // Synchro Wi-Fi locale.
  final _wifiHostController = TextEditingController();
  final _wifiCodeController = TextEditingController();
  List<String> _wifiLocalAddresses = [];
  bool _wifiBusy = false;
  String? _wifiStatusMessage;
  bool _wifiStatusIsError = false;
  bool _wifiScanning = false;
  List<DiscoveredDevice> _discoveredDevices = [];

  // Transfert par fichier.
  bool _fileBusy = false;
  String? _fileStatusMessage;
  bool _fileStatusIsError = false;

  /// Demande le mot de passe de chiffrement du fichier exporté.
  /// Retourne null si annulé, '' pour un export sans chiffrement.
  Future<String?> _askExportPassphrase() async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Protéger la sauvegarde'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Le fichier contient vos contacts. Choisissez un mot de passe pour le chiffrer : '
              'il sera demandé à l\'import sur l\'autre appareil. Notez-le : il ne peut pas être retrouvé.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              obscureText: true,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Mot de passe (4 caractères minimum)', border: OutlineInputBorder()),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
          TextButton(onPressed: () => Navigator.pop(context, ''), child: const Text('Sans mot de passe')),
          FilledButton(
            onPressed: () {
              if (controller.text.length >= 4) Navigator.pop(context, controller.text);
            },
            child: const Text('Chiffrer'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  Future<String?> _askImportPassphrase() async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sauvegarde protégée'),
        content: TextField(
          controller: controller,
          obscureText: true,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Mot de passe de la sauvegarde', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Ouvrir')),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  Future<void> _exportToFile() async {
    final passphrase = await _askExportPassphrase();
    if (passphrase == null || !mounted) return;
    setState(() {
      _fileBusy = true;
      _fileStatusMessage = null;
    });
    try {
      final exported = await _localBackupService.exportToChosenLocation(passphrase: passphrase);
      if (!mounted) return;
      setState(() {
        if (exported) {
          _fileStatusMessage = 'Fichier exporté. Envoyez-le maintenant à l\'autre appareil (WhatsApp, e-mail...), '
              'puis utilisez "Importer un fichier reçu" là-bas.';
          _fileStatusIsError = false;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _fileStatusMessage = 'Échec de l\'export : ${e.toString()}';
        _fileStatusIsError = true;
      });
    } finally {
      if (mounted) setState(() => _fileBusy = false);
    }
  }

  Future<void> _importFromFile() async {
    setState(() {
      _fileBusy = true;
      _fileStatusMessage = null;
    });
    try {
      final imported = await _localBackupService.importFromChosenFile(askPassphrase: _askImportPassphrase);
      if (!mounted) return;
      setState(() {
        if (imported) {
          _fileStatusMessage = 'Import terminé : les contacts, modèles et signatures du fichier ont été ajoutés.';
          _fileStatusIsError = false;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _fileStatusMessage = 'Échec de l\'import — vérifiez que le fichier est bien une sauvegarde exportée par l\'application : ${e.toString()}';
        _fileStatusIsError = true;
      });
    } finally {
      if (mounted) setState(() => _fileBusy = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
    LocalBackupService.customDirPath().then((p) {
      if (mounted) setState(() => _backupFolder = p);
    });
  }

  Future<void> _chooseBackupFolder() async {
    final path = await FilePicker.platform.getDirectoryPath(dialogTitle: 'Dossier des sauvegardes');
    if (path == null) return;
    await LocalBackupService.setCustomDir(path);
    if (mounted) setState(() => _backupFolder = path);
  }

  Future<void> _resetBackupFolder() async {
    await LocalBackupService.setCustomDir(null);
    if (mounted) setState(() => _backupFolder = null);
  }

  @override
  void dispose() {
    _codeInputController.dispose();
    _wifiHostController.dispose();
    _wifiCodeController.dispose();
    LocalWifiSyncServer.instance.stop();
    super.dispose();
  }

  Future<void> _toggleWifiServer() async {
    setState(() => _wifiBusy = true);
    try {
      if (LocalWifiSyncServer.instance.isRunning) {
        await LocalWifiSyncServer.instance.stop();
        if (!mounted) return;
        setState(() {
          _wifiStatusMessage = 'Serveur arrêté.';
          _wifiStatusIsError = false;
        });
      } else {
        await LocalWifiSyncServer.instance.start();
        final addresses = await LocalWifiSyncServer.localAddresses();
        if (!mounted) return;
        setState(() {
          _wifiLocalAddresses = addresses;
          _wifiStatusMessage = addresses.isEmpty
              ? 'Serveur démarré, mais aucune adresse réseau locale détectée — vérifiez que le Wi-Fi est actif.'
              : null;
          _wifiStatusIsError = addresses.isEmpty;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _wifiStatusMessage = friendlyWifiSyncError(e);
        _wifiStatusIsError = true;
      });
    } finally {
      if (mounted) setState(() => _wifiBusy = false);
    }
  }

  Future<void> _scanForDevices() async {
    setState(() {
      _wifiScanning = true;
      _discoveredDevices = [];
    });
    final devices = await LocalWifiSyncServer.discoverDevices();
    if (!mounted) return;
    setState(() {
      _discoveredDevices = devices;
      _wifiScanning = false;
      if (devices.isEmpty) {
        _wifiStatusMessage = 'Aucun appareil trouvé. Vérifiez que l\'autre appareil a bien démarré le serveur '
            'et que les deux sont sur le même Wi-Fi (pas de VPN actif).';
        _wifiStatusIsError = true;
      }
    });
  }

  ({String host, int port})? _parseHostPort() {
    final raw = _wifiHostController.text.trim();
    final parts = raw.split(':');
    if (parts.length != 2) return null;
    final port = int.tryParse(parts[1]);
    if (port == null) return null;
    return (host: parts[0], port: port);
  }

  Future<void> _wifiPush() async {
    final parsed = _parseHostPort();
    final code = _wifiCodeController.text.trim();
    if (parsed == null || code.isEmpty) {
      setState(() {
        _wifiStatusMessage = 'Renseignez l\'adresse (ex : 192.168.1.12:54321) et le code affiché sur l\'autre appareil.';
        _wifiStatusIsError = true;
      });
      return;
    }
    setState(() {
      _wifiBusy = true;
      _wifiStatusMessage = null;
    });
    try {
      await LocalWifiSyncClient().pushTo(parsed.host, parsed.port, code);
      if (!mounted) return;
      setState(() {
        _wifiStatusMessage = 'Données envoyées avec succès vers l\'autre appareil.';
        _wifiStatusIsError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _wifiStatusMessage = friendlyWifiSyncError(e);
        _wifiStatusIsError = true;
      });
    } finally {
      if (mounted) setState(() => _wifiBusy = false);
    }
  }

  Future<void> _wifiPull() async {
    final parsed = _parseHostPort();
    final code = _wifiCodeController.text.trim();
    if (parsed == null || code.isEmpty) {
      setState(() {
        _wifiStatusMessage = 'Renseignez l\'adresse (ex : 192.168.1.12:54321) et le code affiché sur l\'autre appareil.';
        _wifiStatusIsError = true;
      });
      return;
    }
    setState(() {
      _wifiBusy = true;
      _wifiStatusMessage = null;
    });
    try {
      await LocalWifiSyncClient().pullFrom(parsed.host, parsed.port, code);
      if (!mounted) return;
      setState(() {
        _wifiStatusMessage = 'Données récupérées avec succès depuis l\'autre appareil.';
        _wifiStatusIsError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _wifiStatusMessage = friendlyWifiSyncError(e);
        _wifiStatusIsError = true;
      });
    } finally {
      if (mounted) setState(() => _wifiBusy = false);
    }
  }

  bool _syncBusy = false;
  bool _syncOk = true;
  String? _syncSummary;
  DateTime? _lastSyncAt;
  bool _autoSync = true;
  bool _syncAccounts = true;

  Future<void> _syncNow() async {
    setState(() {
      _syncBusy = true;
      _syncSummary = null;
    });
    try {
      final report = await _syncService.syncNow();
      final last = await _syncService.lastSyncAt();
      if (!mounted) return;
      setState(() {
        _syncSummary = report.summary.isEmpty ? 'Rien à synchroniser.' : report.summary;
        _syncOk = report.ok;
        _lastSyncAt = last;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _syncSummary = friendlySyncError(e);
        _syncOk = false;
      });
    } finally {
      if (mounted) setState(() => _syncBusy = false);
    }
  }

  Future<void> _load() async {
    _autoSync = await _syncService.isAutoSyncEnabled();
    _syncAccounts = await _syncService.isAccountSyncEnabled();
    _lastSyncAt = await _syncService.lastSyncAt();
    final code = await _syncService.getOrCreateSyncCode();
    final lastBackup = await _syncService.lastBackupAt();
    final reminderDays = await _syncService.reminderFrequencyDays();
    if (!mounted) return;
    setState(() {
      _syncCode = code;
      _lastBackupAt = lastBackup;
      _reminderDays = reminderDays;
      _loading = false;
    });
  }

  Future<void> _push() async {
    // Détection de conflit : si le cloud a été modifié depuis la dernière
    // fois qu'on l'a récupéré ici, prévenir avant d'écraser silencieusement
    // les changements faits sur l'autre appareil.
    final remoteUpdatedAt = await _syncService.remoteUpdatedAt();
    final lastPulled = await _syncService.lastPulledAt();
    if (!mounted) return;
    if (remoteUpdatedAt != null && (lastPulled == null || remoteUpdatedAt.isAfter(lastPulled))) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Le cloud a changé'),
          content: const Text(
            'Le cloud contient des modifications plus récentes que la dernière fois que vous avez récupéré '
            'des données ici (probablement faites sur votre autre appareil). '
            'Envoyer maintenant écrasera ces modifications. '
            'Il est recommandé de d\'abord cliquer "Récupérer depuis le cloud" pour ne rien perdre.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              child: const Text('Envoyer quand même'),
            ),
          ],
        ),
      );
      if (proceed != true) return;
    }

    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      await _syncService.pushAll();
      final lastBackup = await _syncService.lastBackupAt();
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Contacts, listes, modèles, signatures et textes courts envoyés vers le cloud.';
        _statusIsError = false;
        _lastBackupAt = lastBackup;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = friendlySyncError(e);
        _statusIsError = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pull() async {
    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      await _syncService.pullAll();
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Contacts, listes, modèles, signatures et textes courts récupérés depuis le cloud.';
        _statusIsError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = friendlySyncError(e);
        _statusIsError = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _linkDevice() async {
    if (_codeInputController.text.trim().isEmpty) return;
    await _syncService.setSyncCode(_codeInputController.text);
    await _load();
    if (!mounted) return;
    setState(() {
      _statusMessage = 'Appareil lié. Cliquez "Récupérer depuis le cloud" pour importer vos données.';
      _statusIsError = false;
    });
  }

  Future<void> _createLocalBackupNow() async {
    setState(() => _creatingBackup = true);
    try {
      final file = await _localBackupService.createBackupNow();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(file == null
            ? 'Rien à sauvegarder : aucune donnée sur cet appareil (vos anciennes sauvegardes sont conservées).'
            : 'Sauvegarde locale créée.'),
      ));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Échec : ${e.toString()}')));
    } finally {
      if (mounted) setState(() => _creatingBackup = false);
    }
  }

  Future<void> _showLocalBackups() async {
    final backups = await _localBackupService.listBackups();
    if (!mounted) return;
    if (backups.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Aucune sauvegarde locale pour le moment.')));
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sauvegardes locales'),
        content: SizedBox(
          width: 450,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: backups.length,
            itemBuilder: (context, index) {
              final file = backups[index];
              final name = file.path.split(Platform.pathSeparator).last;
              return ListTile(
                leading: const Icon(Icons.description_outlined),
                title: Text(name),
                trailing: TextButton(
                  onPressed: () async {
                    Navigator.pop(context);
                    await _localBackupService.restoreBackup(file);
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Sauvegarde restaurée (fusion, rien n\'a été écrasé).')),
                    );
                  },
                  child: const Text('Restaurer'),
                ),
              );
            },
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Fermer'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    return Padding(
      padding: const EdgeInsets.all(24),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Synchronisation Windows ↔ Android', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            Text(
              'Synchronise contacts, modèles, signatures, bloc-notes et comptes d\'envoi entre vos appareils. '
              'Les comptes d\'envoi sont chiffrés avant de quitter l\'appareil et se synchronisent par défaut : '
              'vous ne les perdez plus et vous n\'avez plus à les ajouter deux fois.',
              style: TextStyle(color: Colors.grey.shade700),
            ),
            const SizedBox(height: 16),
            SettingsCard(title: 'CLOUD', icon: Icons.cloud_outlined, color: const Color(0xFF2962FF), children: [
            Builder(builder: (context) {
              final daysSince = _lastBackupAt == null ? null : DateTime.now().difference(_lastBackupAt!).inDays;
              final isOld = daysSince == null || daysSince >= _reminderDays;
              return Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: (isOld ? Colors.orange : Colors.green).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(isOld ? Icons.warning_amber_rounded : Icons.check_circle_outline,
                        color: isOld ? Colors.orange : Colors.green),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _lastBackupAt == null
                            ? 'Aucune sauvegarde vers le cloud n\'a encore été faite.'
                            : daysSince == 0
                                ? 'Dernière sauvegarde : aujourd\'hui.'
                                : 'Dernière sauvegarde : il y a $daysSince jour(s).'
                                    '${isOld ? ' Pensez à sauvegarder vos données.' : ''}',
                      ),
                    ),
                  ],
                ),
              );
            }),
            const SizedBox(height: 8),
            Row(
              children: [
                const Text('Me rappeler si aucune sauvegarde depuis : '),
                DropdownButton<int>(
                  value: _reminderDays,
                  items: const [
                    DropdownMenuItem(value: 3, child: Text('3 jours')),
                    DropdownMenuItem(value: 7, child: Text('7 jours')),
                    DropdownMenuItem(value: 14, child: Text('14 jours')),
                    DropdownMenuItem(value: 30, child: Text('30 jours')),
                  ],
                  onChanged: (value) async {
                    if (value == null) return;
                    await _syncService.setReminderFrequencyDays(value);
                    if (!mounted) return;
                    setState(() => _reminderDays = value);
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text('Code de synchronisation de cet appareil', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            SelectableText(_syncCode, style: const TextStyle(fontFamily: 'monospace', fontSize: 13)),
            Text(
              'Ne le partagez avec personne d\'autre que vous-même : il donne accès à vos données synchronisées.',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Synchronisation complète', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 6),
                    Text(
                      'Contacts, listes de contacts, modèles, signatures et textes courts : ce que vous ajoutez, '
                      'modifiez ou supprimez sur un appareil apparaît sur l\'autre. '
                      'Sur le deuxième appareil, il suffit de saisir le même code de synchronisation (plus bas).',
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: _syncBusy ? null : _syncNow,
                      icon: _syncBusy
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.sync),
                      label: const Text('Synchroniser maintenant'),
                    ),
                    if (_lastSyncAt != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          'Dernière synchronisation : ${_lastSyncAt!.day.toString().padLeft(2, '0')}/'
                          '${_lastSyncAt!.month.toString().padLeft(2, '0')} à '
                          '${_lastSyncAt!.hour.toString().padLeft(2, '0')}:${_lastSyncAt!.minute.toString().padLeft(2, '0')}',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    if (_syncSummary != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(_syncSummary!, style: TextStyle(fontSize: 12, color: _syncOk ? Colors.green : Colors.orange)),
                      ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Synchronisation automatique'),
                      subtitle: const Text('Au démarrage puis toutes les 5 minutes, tant que le logiciel est ouvert.'),
                      value: _autoSync,
                      onChanged: (v) async {
                        await _syncService.setAutoSync(v);
                        if (!mounted) return;
                        setState(() => _autoSync = v);
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Inclure mes comptes d\'envoi (chiffrés)'),
                      subtitle: const Text(
                        'Évite de les ajouter une deuxième fois. Mots de passe et connexions Gmail sont chiffrés '
                        'avant l\'envoi : le serveur ne peut pas les lire. Activez-le sur les deux appareils.',
                      ),
                      value: _syncAccounts,
                      onChanged: (v) async {
                        await _syncService.setAccountSync(v);
                        setState(() => _syncAccounts = v);
                      },
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Options avancées : écraser ou remplacer'),
              children: [
            Wrap(
              spacing: 12,
              children: [
                FilledButton.icon(
                  onPressed: _busy ? null : _push,
                  icon: const Icon(Icons.cloud_upload_outlined),
                  label: const Text('Envoyer vers le cloud'),
                ),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _pull,
                  icon: const Icon(Icons.cloud_download_outlined),
                  label: const Text('Récupérer depuis le cloud'),
                ),
              ],
            ),
              ],
            ),
            ]),
            SettingsCard(title: 'LIER UN AUTRE APPAREIL', icon: Icons.link, color: const Color(0xFF9C6BFF), children: [
            Text('Lier un autre appareil', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              'Sur votre autre appareil, ouvrez cette page et copiez son code plus haut, '
              'PUIS collez-le ici pour lier CET appareil au même compte de synchronisation.',
              style: TextStyle(color: Colors.grey.shade700),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _codeInputController,
                    decoration: const InputDecoration(labelText: 'Code de l\'autre appareil', border: OutlineInputBorder()),
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton(onPressed: _linkDevice, child: const Text('Lier')),
              ],
            ),
            if (_statusMessage != null)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(_statusMessage!, style: TextStyle(color: _statusIsError ? Colors.red : Colors.green)),
              ),
            ]),
            SettingsCard(title: 'WI-FI LOCAL', icon: Icons.wifi, color: const Color(0xFF00B0FF), children: [
            Text('Synchronisation Wi-Fi (réseau local)', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              'Transférez vos contacts, modèles et signatures directement entre deux appareils sur le même '
              'Wi-Fi, sans passer par Internet. Un appareil démarre le serveur, l\'autre s\'y connecte avec '
              'l\'adresse et le code affichés.',
              style: TextStyle(color: Colors.grey.shade700),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: _wifiBusy ? null : _toggleWifiServer,
                  icon: Icon(LocalWifiSyncServer.instance.isRunning ? Icons.stop_circle_outlined : Icons.wifi_tethering),
                  label: Text(LocalWifiSyncServer.instance.isRunning ? 'Arrêter le serveur' : 'Démarrer le serveur ici'),
                ),
              ],
            ),
            if (LocalWifiSyncServer.instance.isRunning) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Sur l\'autre appareil, saisissez :', style: TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 8),
                    if (_wifiLocalAddresses.isEmpty)
                      const Text('Adresse réseau introuvable — vérifiez que le Wi-Fi est bien actif.')
                    else
                      ..._wifiLocalAddresses.map(
                        (addr) => SelectableText(
                          'Adresse : $addr:${LocalWifiSyncServer.instance.port}',
                          style: const TextStyle(fontWeight: FontWeight.w700, fontFamily: 'monospace'),
                        ),
                      ),
                    const SizedBox(height: 4),
                    SelectableText(
                      'Code : ${LocalWifiSyncServer.instance.pairingCode}',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18, letterSpacing: 2),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 20),
            const Text('Se connecter à un autre appareil', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _wifiScanning ? null : _scanForDevices,
              icon: _wifiScanning
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.wifi_find),
              label: Text(_wifiScanning ? 'Recherche en cours...' : 'Rechercher les appareils sur le Wi-Fi'),
            ),
            if (_discoveredDevices.isNotEmpty) ...[
              const SizedBox(height: 10),
              ..._discoveredDevices.map(
                (d) => Card(
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    leading: const Icon(Icons.devices_other),
                    title: Text(d.deviceLabel),
                    subtitle: Text('${d.host}:${d.port}'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => setState(() => _wifiHostController.text = '${d.host}:${d.port}'),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),
            TextField(
              controller: _wifiHostController,
              decoration: const InputDecoration(
                labelText: 'Adresse de l\'autre appareil (ex : 192.168.1.12:54321)',
                border: OutlineInputBorder(),
                isDense: true,
                helperText: 'Remplie automatiquement en choisissant un appareil trouvé ci-dessus.',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _wifiCodeController,
              decoration: const InputDecoration(
                labelText: 'Code affiché sur l\'autre appareil',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: _wifiBusy ? null : _wifiPush,
                  icon: const Icon(Icons.upload),
                  label: const Text('Envoyer vers cet appareil'),
                ),
                OutlinedButton.icon(
                  onPressed: _wifiBusy ? null : _wifiPull,
                  icon: const Icon(Icons.download),
                  label: const Text('Récupérer depuis cet appareil'),
                ),
              ],
            ),
            if (_wifiStatusMessage != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_wifiStatusMessage!, style: TextStyle(color: _wifiStatusIsError ? Colors.red : Colors.green)),
              ),
            ]),
            SettingsCard(title: 'TRANSFERT PAR FICHIER', icon: Icons.insert_drive_file_outlined, color: const Color(0xFF26C6A0), children: [
            Row(
              children: [
                const Icon(Icons.verified_outlined, color: Colors.green, size: 20),
                const SizedBox(width: 8),
                Text('Transfert par fichier (le plus fiable)', style: Theme.of(context).textTheme.titleMedium),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Ne dépend d\'aucun réseau entre les deux appareils. Exportez un fichier ici, envoyez-le vous-même '
              'à l\'autre appareil (WhatsApp, e-mail, Google Drive...), puis importez-le là-bas.',
              style: TextStyle(color: Colors.grey.shade700),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: _fileBusy ? null : _exportToFile,
                  icon: const Icon(Icons.file_upload_outlined),
                  label: const Text('Exporter vers un fichier'),
                ),
                OutlinedButton.icon(
                  onPressed: _fileBusy ? null : _importFromFile,
                  icon: const Icon(Icons.file_download_outlined),
                  label: const Text('Importer un fichier reçu'),
                ),
              ],
            ),
            if (_fileStatusMessage != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_fileStatusMessage!, style: TextStyle(color: _fileStatusIsError ? Colors.red : Colors.green)),
              ),
            ]),
            SettingsCard(title: 'SAUVEGARDES LOCALES', icon: Icons.save_outlined, color: const Color(0xFFFF9800), children: [
            Text('Sauvegarde locale automatique', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              'En plus de la synchro cloud, l\'application crée automatiquement une copie locale de vos contacts, '
              'modèles et signatures une fois par jour (les 5 plus récentes sont conservées, sur cet appareil uniquement).',
              style: TextStyle(color: Colors.grey.shade700),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              children: [
                OutlinedButton.icon(
                  onPressed: _creatingBackup ? null : _createLocalBackupNow,
                  icon: const Icon(Icons.save_outlined),
                  label: Text(_creatingBackup ? 'Création...' : 'Créer une sauvegarde maintenant'),
                ),
                OutlinedButton.icon(
                  onPressed: _showLocalBackups,
                  icon: const Icon(Icons.history),
                  label: const Text('Voir les sauvegardes'),
                ),
                if (Platform.isWindows)
                  OutlinedButton.icon(
                    onPressed: _chooseBackupFolder,
                    icon: const Icon(Icons.folder_open),
                    label: const Text('Choisir le dossier'),
                  ),
                if (Platform.isWindows && _backupFolder != null)
                  TextButton(onPressed: _resetBackupFolder, child: const Text('Dossier par défaut')),
              ],
            ),
            if (Platform.isWindows && _backupFolder != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('Dossier actuel : $_backupFolder', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
