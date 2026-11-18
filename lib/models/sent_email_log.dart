class SentEmailLog {
  final String id;
  final String accountEmail;
  final String to;
  final String subject;
  final DateTime sentAt;
  final bool success;
  final String? errorMessage;

  /// Message d'origine gardé dans l'archive (null pour les envois plus anciens).
  final String? messageId;

  SentEmailLog({
    required this.id,
    required this.accountEmail,
    required this.to,
    required this.subject,
    required this.sentAt,
    required this.success,
    this.errorMessage,
    this.messageId,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'accountEmail': accountEmail,
        'to': to,
        'subject': subject,
        'sentAt': sentAt.toIso8601String(),
        'success': success,
        'errorMessage': errorMessage,
        if (messageId != null) 'messageId': messageId,
      };

  factory SentEmailLog.fromJson(Map<String, dynamic> json) => SentEmailLog(
        id: json['id'] as String,
        accountEmail: json['accountEmail'] as String,
        to: json['to'] as String,
        subject: json['subject'] as String,
        sentAt: DateTime.parse(json['sentAt'] as String),
        success: json['success'] as bool,
        errorMessage: json['errorMessage'] as String?,
        messageId: json['messageId'] as String?,
      );
}
