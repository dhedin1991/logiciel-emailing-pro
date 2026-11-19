import 'secure_json.dart';
import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../models/message_template.dart';
import 'trash_service.dart';

class TemplateStorage {
  static const _key = 'message_templates';
  final _storage = const FlutterSecureStorage();

  Future<List<MessageTemplate>> loadTemplates() async {
    return readSecureModels<MessageTemplate>(_storage, _key, MessageTemplate.fromJson);
  }

  Future<void> saveTemplates(List<MessageTemplate> templates) async {
    final raw = jsonEncode(templates.map((t) => t.toJson()).toList());
    await _storage.write(key: _key, value: raw);
  }

  Future<void> addTemplate(MessageTemplate template) async {
    final templates = await loadTemplates();
    templates.add(template);
    await saveTemplates(templates);
  }

  Future<void> removeTemplate(String id) async {
    final templates = await loadTemplates();
    final removed = templates.where((t) => t.id == id).toList();
    templates.removeWhere((t) => t.id == id);
    await saveTemplates(templates);
    if (removed.isNotEmpty) {
      await TrashService.instance.add(
        type: 'template',
        label: removed.first.name,
        payloads: removed.map((t) => t.toJson()).toList(),
      );
    }
  }

  Future<void> updateTemplate(MessageTemplate updated) async {
    final templates = await loadTemplates();
    final index = templates.indexWhere((t) => t.id == updated.id);
    if (index >= 0) {
      templates[index] = updated;
      await saveTemplates(templates);
    }
  }
}
