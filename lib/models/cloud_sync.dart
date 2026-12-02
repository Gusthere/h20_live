import 'dart:convert';

/// Rol del usuario dentro de un local en la nube (Fase 2).
enum CloudRole {
  superadmin('superadmin', 'Superadministrador'),
  admin('admin', 'Administrador'),
  operator('operator', 'Operador');

  const CloudRole(this.code, this.label);

  final String code;
  final String label;

  bool get hasAdminPrivileges =>
      this == CloudRole.superadmin || this == CloudRole.admin;

  static CloudRole fromCode(String? code) {
    return CloudRole.values.firstWhere(
      (r) => r.code == code,
      orElse: () => CloudRole.operator,
    );
  }
}

/// Estado persistido de la sesión de Supabase y del local activo en SQLite local.
class CloudSession {
  const CloudSession({
    required this.supabaseUrl,
    required this.supabaseAnonKey,
    this.userId,
    this.email,
    this.username,
    this.displayName,
    this.accessToken,
    this.refreshToken,
    this.tokenExpiresAt,
    this.storeId,
    this.storeName,
    this.role = CloudRole.operator,
    this.allowOperatorDeleteDebt = false,
    this.lastPulledAt,
    this.initialUploadDone = false,
    this.updatedAt,
  });

  final String supabaseUrl;
  final String supabaseAnonKey;
  final String? userId;
  final String? email;
  final String? username;
  final String? displayName;
  final String? accessToken;
  final String? refreshToken;
  final DateTime? tokenExpiresAt;
  final String? storeId;
  final String? storeName;
  final CloudRole role;
  final bool allowOperatorDeleteDebt;
  final DateTime? lastPulledAt;
  final bool initialUploadDone;
  final DateTime? updatedAt;

  bool get hasServerConfig =>
      supabaseUrl.trim().isNotEmpty && supabaseAnonKey.trim().isNotEmpty;

  bool get isAuthenticated =>
      hasServerConfig &&
      userId != null &&
      userId!.isNotEmpty &&
      accessToken != null &&
      accessToken!.isNotEmpty;

  bool get hasActiveStore =>
      isAuthenticated && storeId != null && storeId!.isNotEmpty;

  bool get isSuperAdmin => hasActiveStore && role == CloudRole.superadmin;

  bool get isAdmin => hasActiveStore && role.hasAdminPrivileges;

  bool get isTokenExpiringSoon {
    if (tokenExpiresAt == null) return false;
    return DateTime.now().isAfter(
      tokenExpiresAt!.subtract(const Duration(seconds: 60)),
    );
  }

  CloudSession copyWith({
    String? supabaseUrl,
    String? supabaseAnonKey,
    String? userId,
    bool clearAuth = false,
    String? email,
    String? username,
    String? displayName,
    String? accessToken,
    String? refreshToken,
    DateTime? tokenExpiresAt,
    String? storeId,
    bool clearStore = false,
    String? storeName,
    CloudRole? role,
    bool? allowOperatorDeleteDebt,
    DateTime? lastPulledAt,
    bool? initialUploadDone,
    DateTime? updatedAt,
  }) {
    return CloudSession(
      supabaseUrl: supabaseUrl ?? this.supabaseUrl,
      supabaseAnonKey: supabaseAnonKey ?? this.supabaseAnonKey,
      userId: clearAuth ? null : (userId ?? this.userId),
      email: clearAuth ? null : (email ?? this.email),
      username: clearAuth ? null : (username ?? this.username),
      displayName: clearAuth ? null : (displayName ?? this.displayName),
      accessToken: clearAuth ? null : (accessToken ?? this.accessToken),
      refreshToken: clearAuth ? null : (refreshToken ?? this.refreshToken),
      tokenExpiresAt: clearAuth
          ? null
          : (tokenExpiresAt ?? this.tokenExpiresAt),
      storeId: (clearAuth || clearStore) ? null : (storeId ?? this.storeId),
      storeName: (clearAuth || clearStore)
          ? null
          : (storeName ?? this.storeName),
      role: (clearAuth || clearStore)
          ? CloudRole.operator
          : (role ?? this.role),
      allowOperatorDeleteDebt:
          allowOperatorDeleteDebt ?? this.allowOperatorDeleteDebt,
      lastPulledAt: (clearAuth || clearStore)
          ? null
          : (lastPulledAt ?? this.lastPulledAt),
      initialUploadDone: (clearAuth || clearStore)
          ? false
          : (initialUploadDone ?? this.initialUploadDone),
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toMap() => {
    'id': 1,
    'supabase_url': supabaseUrl,
    'supabase_anon_key': supabaseAnonKey,
    'user_id': userId,
    'email': email,
    'username': username,
    'display_name': displayName,
    'access_token': accessToken,
    'refresh_token': refreshToken,
    'token_expires_at': tokenExpiresAt?.toIso8601String(),
    'store_id': storeId,
    'store_name': storeName,
    'role': role.code,
    'allow_operator_delete_debt': allowOperatorDeleteDebt ? 1 : 0,
    'last_pulled_at': lastPulledAt?.toIso8601String(),
    'initial_upload_done': initialUploadDone ? 1 : 0,
    'updated_at': (updatedAt ?? DateTime.now()).toIso8601String(),
  };

  factory CloudSession.fromMap(Map<String, Object?> map) {
    return CloudSession(
      supabaseUrl: (map['supabase_url'] as String?) ?? '',
      supabaseAnonKey: (map['supabase_anon_key'] as String?) ?? '',
      userId: map['user_id'] as String?,
      email: map['email'] as String?,
      username: map['username'] as String?,
      displayName: map['display_name'] as String?,
      accessToken: map['access_token'] as String?,
      refreshToken: map['refresh_token'] as String?,
      tokenExpiresAt: map['token_expires_at'] != null
          ? DateTime.tryParse(map['token_expires_at'] as String)
          : null,
      storeId: map['store_id'] as String?,
      storeName: map['store_name'] as String?,
      role: CloudRole.fromCode(map['role'] as String?),
      allowOperatorDeleteDebt:
          (map['allow_operator_delete_debt'] as int? ?? 0) == 1,
      lastPulledAt: map['last_pulled_at'] != null
          ? DateTime.tryParse(map['last_pulled_at'] as String)
          : null,
      initialUploadDone: (map['initial_upload_done'] as int? ?? 0) == 1,
      updatedAt: map['updated_at'] != null
          ? DateTime.tryParse(map['updated_at'] as String)
          : null,
    );
  }
}

/// Evento inmutable encolado en `sync_outbox` para envío idempotente al reconectarse.
class SyncOutboxEvent {
  const SyncOutboxEvent({
    required this.id,
    required this.eventType,
    required this.payload,
    required this.createdAt,
    this.attempts = 0,
    this.lastError,
  });

  final String id;
  final String eventType;
  final Map<String, dynamic> payload;
  final DateTime createdAt;
  final int attempts;
  final String? lastError;

  Map<String, dynamic> toRpcEvent() => {
    'event_id': id,
    'type': eventType,
    'payload': payload,
  };

  Map<String, Object?> toMap() => {
    'id': id,
    'event_type': eventType,
    'payload_json': jsonEncode(payload),
    'created_at': createdAt.toIso8601String(),
    'attempts': attempts,
    'last_error': lastError,
  };

  factory SyncOutboxEvent.fromMap(Map<String, Object?> map) {
    Map<String, dynamic> decoded = {};
    final raw = map['payload_json'] as String?;
    if (raw != null && raw.isNotEmpty) {
      final parsed = jsonDecode(raw);
      if (parsed is Map<String, dynamic>) {
        decoded = parsed;
      }
    }
    return SyncOutboxEvent(
      id: map['id'] as String,
      eventType: map['event_type'] as String,
      payload: decoded,
      createdAt:
          DateTime.tryParse((map['created_at'] as String?) ?? '') ??
          DateTime.now(),
      attempts: (map['attempts'] as int?) ?? 0,
      lastError: map['last_error'] as String?,
    );
  }
}

/// Miembro de un local (visible en el panel del local).
class StoreMemberInfo {
  const StoreMemberInfo({
    required this.userId,
    required this.username,
    required this.displayName,
    required this.role,
  });

  final String userId;
  final String username;
  final String displayName;
  final CloudRole role;
}

/// Código de invitación temporal generado por un administrador.
class StoreInviteInfo {
  const StoreInviteInfo({
    required this.code,
    required this.role,
    required this.expiresAt,
  });

  final String code;
  final CloudRole role;
  final DateTime expiresAt;
}

/// Solicitud temporal (15 min) de traspaso del puesto de Superadministrador.
class OwnershipTransferInfo {
  const OwnershipTransferInfo({
    required this.id,
    required this.storeId,
    required this.fromUserId,
    required this.toUserId,
    required this.status,
    required this.expiresAt,
    this.fromUsername,
    this.toUsername,
  });

  final String id;
  final String storeId;
  final String fromUserId;
  final String toUserId;
  final String status;
  final DateTime expiresAt;
  final String? fromUsername;
  final String? toUsername;

  bool get isPending =>
      status == 'pending' && expiresAt.isAfter(DateTime.now());

  Duration get remainingTime {
    final diff = expiresAt.difference(DateTime.now());
    return diff.isNegative ? Duration.zero : diff;
  }
}

/// Resumen de un ciclo de sincronización (push + pull).
class SyncRunResult {
  const SyncRunResult({
    this.pushedCount = 0,
    this.pulledCount = 0,
    this.conflicts = const [],
    this.clockDriftSeconds = 0,
    this.errorMessage,
    this.membershipRevoked = false,
  });

  final int pushedCount;
  final int pulledCount;
  final List<Map<String, dynamic>> conflicts;
  final int clockDriftSeconds;
  final String? errorMessage;
  final bool membershipRevoked;

  bool get isSuccess => errorMessage == null && !membershipRevoked;
}
