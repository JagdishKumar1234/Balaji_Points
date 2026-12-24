import 'package:cloud_firestore/cloud_firestore.dart';

/// A branch admin's announcement (`greetings/{id}`): a message and an
/// optional photo, shown on the Home of that branch's members.
class GreetingItem {
  /// An announcement is shown for this long after the admin posts it.
  static const validFor = Duration(hours: 24);

  /// Whether the record [data] is still shown at [now]: switched on and
  /// within [validFor] of posting (`expiresAt`, or `createdAt` + 24 h for
  /// records saved before expiry was set).
  static bool isLive(Map<String, dynamic>? data, {DateTime? now}) {
    if (data == null || data['active'] != true) return false;
    final at = now ?? DateTime.now();
    final expires = data['expiresAt'];
    if (expires is Timestamp) return at.isBefore(expires.toDate());
    final created = data['createdAt'];
    if (created is Timestamp) {
      return at.isBefore(created.toDate().add(validFor));
    }
    return false;
  }

  final String id;
  final String message;
  final DateTime createdAt;
  final String createdBy;
  final bool active;
  final DateTime? expiresAt;
  final String? imageUrl;

  GreetingItem({
    required this.id,
    required this.message,
    required this.createdAt,
    required this.createdBy,
    required this.active,
    this.expiresAt,
    this.imageUrl,
  });

  factory GreetingItem.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    return GreetingItem.fromJson(data, doc.id);
  }

  factory GreetingItem.fromJson(Map<String, dynamic> json, [String? id]) {
    return GreetingItem(
      id: id ?? json['id'] as String,
      message: json['message'] as String,
      createdAt: json['createdAt'] != null
          ? (json['createdAt'] as Timestamp).toDate()
          : DateTime.now(),
      createdBy: json['createdBy'] as String? ?? '',
      active: json['active'] as bool? ?? false,
      expiresAt: json['expiresAt'] != null
          ? (json['expiresAt'] as Timestamp).toDate()
          : null,
      imageUrl: json['imageUrl'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'message': message,
      'createdAt': Timestamp.fromDate(createdAt),
      'createdBy': createdBy,
      'active': active,
      'expiresAt': expiresAt != null ? Timestamp.fromDate(expiresAt!) : null,
      'imageUrl': imageUrl,
    };
  }

  GreetingItem copyWith({
    String? id,
    String? message,
    DateTime? createdAt,
    String? createdBy,
    bool? active,
    DateTime? expiresAt,
    String? imageUrl,
  }) {
    return GreetingItem(
      id: id ?? this.id,
      message: message ?? this.message,
      createdAt: createdAt ?? this.createdAt,
      createdBy: createdBy ?? this.createdBy,
      active: active ?? this.active,
      expiresAt: expiresAt ?? this.expiresAt,
      imageUrl: imageUrl ?? this.imageUrl,
    );
  }
}
