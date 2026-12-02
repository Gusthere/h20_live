import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../models/app_settings.dart';
import '../models/cloud_sync.dart';
import '../models/tank.dart';

class CloudApiException implements Exception {
  const CloudApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Cliente REST ultraligero para Supabase (Auth + PostgREST RPC + Edge Functions + Storage)
/// construido sobre `package:http`, sin dependencias pesadas extra y 100% testeable.
class SupabaseCloudClient {
  SupabaseCloudClient({http.Client? httpClient})
    : _client = httpClient ?? http.Client();

  static const String defaultUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: '',
  );
  static const String defaultAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: '',
  );

  /// Indica si el APK ya trae embebidos `SUPABASE_URL` y `SUPABASE_ANON_KEY` vía `--dart-define`.
  static bool get hasCompiledConfig =>
      defaultUrl.trim().isNotEmpty && defaultAnonKey.trim().isNotEmpty;

  final http.Client _client;

  static String normalizeUrl(String raw) {
    var clean = raw.trim();
    while (clean.endsWith('/')) {
      clean = clean.substring(0, clean.length - 1);
    }
    return clean;
  }

  /// Construye headers compatibles tanto con la nueva **Publishable Key** (`sb_publishable_...`)
  /// como con la antigua **Anon Key JWT** (`eyJ...`).
  Map<String, String> _headers(String apiKey, {String? accessToken}) {
    final headers = <String, String>{
      'apikey': apiKey,
      'Content-Type': 'application/json',
    };
    if (accessToken != null && accessToken.isNotEmpty) {
      headers['Authorization'] = 'Bearer $accessToken';
    } else if (!apiKey.startsWith('sb_')) {
      headers['Authorization'] = 'Bearer $apiKey';
    }
    return headers;
  }

  String _extractError(http.Response resp, String fallback) {
    try {
      final decoded = jsonDecode(resp.body);
      if (decoded is Map<String, dynamic>) {
        final msg =
            decoded['msg'] ??
            decoded['message'] ??
            decoded['error_description'] ??
            decoded['error'];
        if (msg is String && msg.trim().isNotEmpty) return msg.trim();
      }
    } catch (_) {}
    return '$fallback (HTTP ${resp.statusCode})';
  }

  /// Registra una nueva cuenta con correo, nombre de usuario único y contraseña.
  Future<CloudSession> signUp({
    required String supabaseUrl,
    required String supabaseAnonKey,
    required String email,
    required String username,
    required String displayName,
    required String password,
  }) async {
    final baseUrl = normalizeUrl(supabaseUrl);
    final cleanEmail = email.trim().toLowerCase();
    final cleanUsername = username.trim().toLowerCase();
    final resp = await _client
        .post(
          Uri.parse('$baseUrl/auth/v1/signup'),
          headers: _headers(supabaseAnonKey),
          body: jsonEncode({
            'email': cleanEmail,
            'password': password,
            'data': {
              'username': cleanUsername,
              'display_name': displayName.trim().isEmpty
                  ? cleanUsername
                  : displayName.trim(),
            },
          }),
        )
        .timeout(const Duration(seconds: 12));

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw CloudApiException(
        _extractError(resp, 'No se pudo crear la cuenta'),
        statusCode: resp.statusCode,
      );
    }

    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final accessToken = data['access_token'] as String?;
    final refreshToken = data['refresh_token'] as String?;
    final expiresIn = (data['expires_in'] as num?)?.toInt() ?? 3600;
    final user = (data['user'] as Map<String, dynamic>?) ?? data;
    final userId = user['id'] as String?;

    if (accessToken == null || userId == null) {
      throw const CloudApiException(
        'Cuenta creada. Verifica tu correo electrónico y luego inicia sesión.',
      );
    }

    return CloudSession(
      supabaseUrl: baseUrl,
      supabaseAnonKey: supabaseAnonKey.trim(),
      userId: userId,
      email: cleanEmail,
      username: cleanUsername,
      displayName: displayName.trim().isEmpty
          ? cleanUsername
          : displayName.trim(),
      accessToken: accessToken,
      refreshToken: refreshToken,
      tokenExpiresAt: DateTime.now().add(Duration(seconds: expiresIn)),
      updatedAt: DateTime.now(),
    );
  }

  /// Inicia sesión aceptando **correo electrónico o nombre de usuario**.
  Future<CloudSession> signInWithIdentifier({
    required String supabaseUrl,
    required String supabaseAnonKey,
    required String identifier,
    required String password,
  }) async {
    final baseUrl = normalizeUrl(supabaseUrl);
    final cleanId = identifier.trim().toLowerCase();
    var resolvedEmail = cleanId;

    if (!cleanId.contains('@')) {
      final resolveResp = await _client
          .post(
            Uri.parse('$baseUrl/rest/v1/rpc/resolve_login_email'),
            headers: _headers(supabaseAnonKey),
            body: jsonEncode({'p_identifier': cleanId}),
          )
          .timeout(const Duration(seconds: 10));

      if (resolveResp.statusCode < 200 || resolveResp.statusCode >= 300) {
        throw CloudApiException(
          _extractError(resolveResp, 'No se pudo verificar el usuario'),
          statusCode: resolveResp.statusCode,
        );
      }
      final decoded = jsonDecode(resolveResp.body);
      if (decoded is! String || decoded.trim().isEmpty) {
        throw const CloudApiException(
          'No se encontró ninguna cuenta con ese nombre de usuario.',
        );
      }
      resolvedEmail = decoded.trim().toLowerCase();
    }

    final authResp = await _client
        .post(
          Uri.parse('$baseUrl/auth/v1/token?grant_type=password'),
          headers: _headers(supabaseAnonKey),
          body: jsonEncode({'email': resolvedEmail, 'password': password}),
        )
        .timeout(const Duration(seconds: 12));

    if (authResp.statusCode < 200 || authResp.statusCode >= 300) {
      throw CloudApiException(
        _extractError(authResp, 'Credenciales inválidas'),
        statusCode: authResp.statusCode,
      );
    }

    final authData = jsonDecode(authResp.body) as Map<String, dynamic>;
    final accessToken = authData['access_token'] as String;
    final refreshToken = authData['refresh_token'] as String?;
    final expiresIn = (authData['expires_in'] as num?)?.toInt() ?? 3600;
    final user = (authData['user'] as Map<String, dynamic>?) ?? {};
    final userId = user['id'] as String;

    var session = CloudSession(
      supabaseUrl: baseUrl,
      supabaseAnonKey: supabaseAnonKey.trim(),
      userId: userId,
      email: resolvedEmail,
      username: cleanId.contains('@') ? null : cleanId,
      accessToken: accessToken,
      refreshToken: refreshToken,
      tokenExpiresAt: DateTime.now().add(Duration(seconds: expiresIn)),
      updatedAt: DateTime.now(),
    );

    session = await _hydrateProfileAndStore(session);
    return session;
  }

  /// Refresca el JWT cuando está próximo a vencer.
  Future<CloudSession> refreshSession(CloudSession session) async {
    if (session.refreshToken == null || session.refreshToken!.isEmpty) {
      return session;
    }
    final resp = await _client
        .post(
          Uri.parse('${session.supabaseUrl}/auth/v1/token?grant_type=refresh_token'),
          headers: _headers(session.supabaseAnonKey),
          body: jsonEncode({'refresh_token': session.refreshToken}),
        )
        .timeout(const Duration(seconds: 10));

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw CloudApiException(
        _extractError(resp, 'Sesión expirada; inicia sesión nuevamente'),
        statusCode: resp.statusCode,
      );
    }

    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final expiresIn = (data['expires_in'] as num?)?.toInt() ?? 3600;
    return session.copyWith(
      accessToken: data['access_token'] as String?,
      refreshToken: data['refresh_token'] as String? ?? session.refreshToken,
      tokenExpiresAt: DateTime.now().add(Duration(seconds: expiresIn)),
      updatedAt: DateTime.now(),
    );
  }

  Future<CloudSession> _hydrateProfileAndStore(CloudSession session) async {
    var updated = session;
    try {
      final profResp = await _client
          .get(
            Uri.parse(
              '${session.supabaseUrl}/rest/v1/profiles?id=eq.${session.userId}&select=username,display_name,email&limit=1',
            ),
            headers: _headers(
              session.supabaseAnonKey,
              accessToken: session.accessToken,
            ),
          )
          .timeout(const Duration(seconds: 8));
      if (profResp.statusCode == 200) {
        final list = jsonDecode(profResp.body);
        if (list is List && list.isNotEmpty) {
          final p = list.first as Map<String, dynamic>;
          updated = updated.copyWith(
            username: p['username'] as String?,
            displayName: p['display_name'] as String?,
            email: p['email'] as String?,
          );
        }
      }

      final memResp = await _client
          .get(
            Uri.parse(
              '${session.supabaseUrl}/rest/v1/store_members?user_id=eq.${session.userId}&select=store_id,role,stores(name,allow_operator_delete_debt)&limit=1',
            ),
            headers: _headers(
              session.supabaseAnonKey,
              accessToken: session.accessToken,
            ),
          )
          .timeout(const Duration(seconds: 8));
      if (memResp.statusCode == 200) {
        final list = jsonDecode(memResp.body);
        if (list is List && list.isNotEmpty) {
          final row = list.first as Map<String, dynamic>;
          final storeMap = row['stores'] as Map<String, dynamic>?;
          updated = updated.copyWith(
            storeId: row['store_id'] as String?,
            role: CloudRole.fromCode(row['role'] as String?),
            storeName: storeMap?['name'] as String?,
            allowOperatorDeleteDebt:
                (storeMap?['allow_operator_delete_debt'] as bool?) ?? false,
            // Al iniciar sesión en un local que YA existe en la nube, prevalecen
            // siempre los datos de la nube (sin pedir migración inicial local).
            initialUploadDone: true,
          );
        }
      }
    } catch (_) {}
    return updated;
  }

  /// Crea un nuevo local con el usuario autenticado como Administrador.
  Future<CloudSession> createStore({
    required CloudSession session,
    required String storeName,
  }) async {
    final resp = await _client
        .post(
          Uri.parse('${session.supabaseUrl}/rest/v1/rpc/create_store_with_admin'),
          headers: _headers(
            session.supabaseAnonKey,
            accessToken: session.accessToken,
          ),
          body: jsonEncode({'p_store_name': storeName.trim()}),
        )
        .timeout(const Duration(seconds: 12));

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw CloudApiException(
        _extractError(resp, 'No se pudo crear el local'),
        statusCode: resp.statusCode,
      );
    }

    final storeId = jsonDecode(resp.body) as String;
    return session.copyWith(
      storeId: storeId,
      storeName: storeName.trim(),
      role: CloudRole.superadmin,
      allowOperatorDeleteDebt: false,
      updatedAt: DateTime.now(),
    );
  }

  /// Genera un código de invitación de 6 caracteres (solo admin).
  Future<StoreInviteInfo> createInvite({
    required CloudSession session,
    CloudRole role = CloudRole.operator,
  }) async {
    final resp = await _client
        .post(
          Uri.parse('${session.supabaseUrl}/rest/v1/rpc/create_store_invite'),
          headers: _headers(
            session.supabaseAnonKey,
            accessToken: session.accessToken,
          ),
          body: jsonEncode({
            'p_store_id': session.storeId,
            'p_role': role.code,
          }),
        )
        .timeout(const Duration(seconds: 10));

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw CloudApiException(
        _extractError(resp, 'No se pudo generar la invitación'),
        statusCode: resp.statusCode,
      );
    }

    final map = jsonDecode(resp.body) as Map<String, dynamic>;
    return StoreInviteInfo(
      code: map['code'] as String,
      role: CloudRole.fromCode(map['role'] as String?),
      expiresAt:
          DateTime.tryParse((map['expires_at'] as String?) ?? '') ??
          DateTime.now().add(const Duration(hours: 24)),
    );
  }

  /// Une al usuario autenticado a un local existente mediante código de 6 caracteres.
  Future<CloudSession> joinStoreByInvite({
    required CloudSession session,
    required String code,
  }) async {
    final resp = await _client
        .post(
          Uri.parse('${session.supabaseUrl}/rest/v1/rpc/join_store_by_invite'),
          headers: _headers(
            session.supabaseAnonKey,
            accessToken: session.accessToken,
          ),
          body: jsonEncode({'p_code': code.trim().toUpperCase()}),
        )
        .timeout(const Duration(seconds: 12));

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw CloudApiException(
        _extractError(resp, 'Código de invitación inválido o expirado'),
        statusCode: resp.statusCode,
      );
    }

    final map = jsonDecode(resp.body) as Map<String, dynamic>;
    return session.copyWith(
      storeId: map['store_id'] as String?,
      storeName: map['store_name'] as String?,
      role: CloudRole.fromCode(map['role'] as String?),
      initialUploadDone: true,
      updatedAt: DateTime.now(),
    );
  }

  /// Lista los miembros actuales del local.
  Future<List<StoreMemberInfo>> fetchStoreMembers(CloudSession session) async {
    if (!session.hasActiveStore) return const [];
    final resp = await _client
        .get(
          Uri.parse(
            '${session.supabaseUrl}/rest/v1/store_members?store_id=eq.${session.storeId}&select=user_id,role,profiles(username,display_name)',
          ),
          headers: _headers(
            session.supabaseAnonKey,
            accessToken: session.accessToken,
          ),
        )
        .timeout(const Duration(seconds: 10));

    if (resp.statusCode != 200) return const [];
    final rows = jsonDecode(resp.body);
    if (rows is! List) return const [];
    return rows.map((raw) {
      final map = raw as Map<String, dynamic>;
      final profile = map['profiles'] as Map<String, dynamic>?;
      return StoreMemberInfo(
        userId: map['user_id'] as String,
        username: (profile?['username'] as String?) ?? 'usuario',
        displayName: (profile?['display_name'] as String?) ?? '',
        role: CloudRole.fromCode(map['role'] as String?),
      );
    }).toList();
  }

  /// Verifica el rol vigente del usuario en el local (`null` si fue expulsado).
  Future<CloudRole?> fetchCurrentUserRole(CloudSession session) async {
    if (!session.hasActiveStore || session.userId == null) return null;
    final resp = await _client
        .get(
          Uri.parse(
            '${session.supabaseUrl}/rest/v1/store_members?store_id=eq.${session.storeId}&user_id=eq.${session.userId}&select=role&limit=1',
          ),
          headers: _headers(
            session.supabaseAnonKey,
            accessToken: session.accessToken,
          ),
        )
        .timeout(const Duration(seconds: 8));
    if (resp.statusCode != 200) return session.role;
    final rows = jsonDecode(resp.body);
    if (rows is! List || rows.isEmpty) return null;
    final row = rows.first as Map<String, dynamic>;
    return CloudRole.fromCode(row['role'] as String?);
  }

  /// Re-autentica con la contraseña actual antes de acciones críticas (ej. traspaso Superadmin).
  Future<CloudSession> verifyPasswordReauth({
    required CloudSession session,
    required String password,
  }) async {
    final email = session.email?.trim().toLowerCase() ?? '';
    if (email.isEmpty || password.isEmpty) {
      throw const CloudApiException(
        'Ingresa tu contraseña actual para validar tu identidad.',
      );
    }
    final resp = await _client
        .post(
          Uri.parse('${session.supabaseUrl}/auth/v1/token?grant_type=password'),
          headers: _headers(session.supabaseAnonKey),
          body: jsonEncode({'email': email, 'password': password}),
        )
        .timeout(const Duration(seconds: 12));

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw const CloudApiException(
        'Contraseña incorrecta. Verifica tu identidad e intenta de nuevo.',
      );
    }

    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final expiresIn = (data['expires_in'] as num?)?.toInt() ?? 3600;
    return session.copyWith(
      accessToken: data['access_token'] as String? ?? session.accessToken,
      refreshToken: data['refresh_token'] as String? ?? session.refreshToken,
      tokenExpiresAt: DateTime.now().add(Duration(seconds: expiresIn)),
      updatedAt: DateTime.now(),
    );
  }

  /// Expulsa a un miembro del local respetando jerarquía (Superadmin a cualquiera; Admin solo a Operador).
  Future<void> removeStoreMember({
    required CloudSession session,
    required String targetUserId,
  }) async {
    final resp = await _client
        .post(
          Uri.parse('${session.supabaseUrl}/rest/v1/rpc/remove_store_member'),
          headers: _headers(
            session.supabaseAnonKey,
            accessToken: session.accessToken,
          ),
          body: jsonEncode({
            'p_store_id': session.storeId,
            'p_target_user_id': targetUserId,
          }),
        )
        .timeout(const Duration(seconds: 10));

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw CloudApiException(
        _extractError(resp, 'No se pudo expulsar al miembro del local'),
        statusCode: resp.statusCode,
      );
    }
  }

  /// Cambia el rol de un miembro (`admin` ↔ `operator`). Solo Superadmin.
  Future<void> updateStoreMemberRole({
    required CloudSession session,
    required String targetUserId,
    required CloudRole newRole,
  }) async {
    final resp = await _client
        .post(
          Uri.parse(
            '${session.supabaseUrl}/rest/v1/rpc/update_store_member_role',
          ),
          headers: _headers(
            session.supabaseAnonKey,
            accessToken: session.accessToken,
          ),
          body: jsonEncode({
            'p_store_id': session.storeId,
            'p_target_user_id': targetUserId,
            'p_new_role': newRole.code,
          }),
        )
        .timeout(const Duration(seconds: 10));

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw CloudApiException(
        _extractError(resp, 'No se pudo cambiar el rol del miembro'),
        statusCode: resp.statusCode,
      );
    }
  }

  /// Consulta si existe una solicitud vigente (15 min) de traspaso de Superadministrador.
  Future<OwnershipTransferInfo?> fetchPendingOwnershipTransfer(
    CloudSession session,
  ) async {
    if (!session.isAdmin) return null;
    final resp = await _client
        .get(
          Uri.parse(
            '${session.supabaseUrl}/rest/v1/store_ownership_transfers?store_id=eq.${session.storeId}&status=eq.pending&order=created_at.desc&limit=1',
          ),
          headers: _headers(
            session.supabaseAnonKey,
            accessToken: session.accessToken,
          ),
        )
        .timeout(const Duration(seconds: 8));
    if (resp.statusCode != 200) return null;
    final rows = jsonDecode(resp.body);
    if (rows is! List || rows.isEmpty) return null;
    final row = rows.first as Map<String, dynamic>;
    final expiresAt =
        DateTime.tryParse((row['expires_at'] as String?) ?? '')?.toLocal() ??
        DateTime.now().subtract(const Duration(seconds: 1));
    final info = OwnershipTransferInfo(
      id: row['id'] as String,
      storeId: row['store_id'] as String,
      fromUserId: row['from_user_id'] as String,
      toUserId: row['to_user_id'] as String,
      status: (row['status'] as String?) ?? 'pending',
      expiresAt: expiresAt,
    );
    return info.isPending ? info : null;
  }

  /// Inicia una solicitud de traspaso de Superadministrador (expira en 15 min).
  Future<OwnershipTransferInfo> requestOwnershipTransfer({
    required CloudSession session,
    required String targetUserId,
  }) async {
    final resp = await _client
        .post(
          Uri.parse(
            '${session.supabaseUrl}/rest/v1/rpc/request_ownership_transfer',
          ),
          headers: _headers(
            session.supabaseAnonKey,
            accessToken: session.accessToken,
          ),
          body: jsonEncode({
            'p_store_id': session.storeId,
            'p_target_user_id': targetUserId,
          }),
        )
        .timeout(const Duration(seconds: 12));

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw CloudApiException(
        _extractError(resp, 'No se pudo iniciar el traspaso de propiedad'),
        statusCode: resp.statusCode,
      );
    }
    final map = jsonDecode(resp.body) as Map<String, dynamic>;
    return OwnershipTransferInfo(
      id: map['id'] as String,
      storeId: map['store_id'] as String,
      fromUserId: map['from_user_id'] as String,
      toUserId: map['to_user_id'] as String,
      status: (map['status'] as String?) ?? 'pending',
      expiresAt:
          DateTime.tryParse((map['expires_at'] as String?) ?? '')?.toLocal() ??
          DateTime.now().add(const Duration(minutes: 15)),
    );
  }

  /// Acepta una solicitud vigente de traspaso (solo el Admin receptor).
  Future<void> acceptOwnershipTransfer({
    required CloudSession session,
    required String transferId,
  }) async {
    final resp = await _client
        .post(
          Uri.parse(
            '${session.supabaseUrl}/rest/v1/rpc/accept_ownership_transfer',
          ),
          headers: _headers(
            session.supabaseAnonKey,
            accessToken: session.accessToken,
          ),
          body: jsonEncode({'p_transfer_id': transferId}),
        )
        .timeout(const Duration(seconds: 12));

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw CloudApiException(
        _extractError(resp, 'No se pudo completar el traspaso de propiedad'),
        statusCode: resp.statusCode,
      );
    }
  }

  /// Cancela (o rechaza) una solicitud pendiente de traspaso.
  Future<void> cancelOwnershipTransfer({
    required CloudSession session,
    required String transferId,
  }) async {
    final resp = await _client
        .post(
          Uri.parse(
            '${session.supabaseUrl}/rest/v1/rpc/cancel_ownership_transfer',
          ),
          headers: _headers(
            session.supabaseAnonKey,
            accessToken: session.accessToken,
          ),
          body: jsonEncode({'p_transfer_id': transferId}),
        )
        .timeout(const Duration(seconds: 10));

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw CloudApiException(
        _extractError(resp, 'No se pudo cancelar la solicitud de traspaso'),
        statusCode: resp.statusCode,
      );
    }
  }

  /// Actualiza la configuración comercial del local en la nube (solo ADMIN).
  Future<void> updateStoreSettings({
    required CloudSession session,
    required AppSettings settings,
    bool? allowOperatorDeleteDebt,
    String? qrObjectPath,
    bool clearQrObjectPath = false,
  }) async {
    if (!session.isAdmin) return;
    final body = <String, dynamic>{
      'base_refill_20l_usd': settings.baseRefill20LUsd,
      'bottle_1l_bs': settings.bottle1LBs,
      'jug_with_refill_20l_bs': settings.jugWithRefill20LBs,
      'jug_only_20l_bs': settings.jugOnly20LBs,
      'exchange_rate_bs': settings.exchangeRateBs,
      'is_manual_rate_override': settings.isManualRateOverride,
      if (settings.rateUpdatedAt != null)
        'rate_updated_at': settings.rateUpdatedAt!.toUtc().toIso8601String(),
      'rounding_enabled': settings.roundingEnabled,
      'rounding_multiple': settings.roundingMultiple,
      'debt_rate_policy': settings.debtRatePolicy.code,
      'cash_tolerance_enabled': settings.cashToleranceEnabled,
      'cash_tolerance_bs': settings.cashToleranceBs,
      'bottle_rinse_waste_ml': settings.bottleRinseWasteMl,
      'filtration_yield_percent': settings.filtrationYieldPercent,
      'pago_movil_bank_code': settings.pagoMovilBankCode,
      'pago_movil_phone': settings.pagoMovilPhone,
      'pago_movil_doc_type': settings.pagoMovilDocType,
      'pago_movil_id_number': settings.pagoMovilIdNumber,
      'allow_operator_delete_debt': ?allowOperatorDeleteDebt,
      if (clearQrObjectPath)
        'pago_movil_qr_object_path': null
      else
        'pago_movil_qr_object_path': ?qrObjectPath,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };

    final resp = await _client
        .patch(
          Uri.parse('${session.supabaseUrl}/rest/v1/stores?id=eq.${session.storeId}'),
          headers: _headers(
            session.supabaseAnonKey,
            accessToken: session.accessToken,
          ),
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 10));

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw CloudApiException(
        _extractError(resp, 'No se pudo actualizar la configuración del local'),
        statusCode: resp.statusCode,
      );
    }
  }

  /// Actualiza capacidad útil y umbral de alerta de un tanque en la nube (solo ADMIN).
  Future<void> updateTankConfig({
    required CloudSession session,
    required TankEntity tank,
  }) async {
    if (!session.isAdmin || !session.hasActiveStore) return;
    final resp = await _client
        .patch(
          Uri.parse(
            '${session.supabaseUrl}/rest/v1/tanks?store_id=eq.${session.storeId}&id=eq.${tank.id.code}',
          ),
          headers: _headers(
            session.supabaseAnonKey,
            accessToken: session.accessToken,
          ),
          body: jsonEncode({
            'usable_capacity_liters': tank.usableCapacityLiters,
            'low_alert_percent': tank.lowAlertPercent,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          }),
        )
        .timeout(const Duration(seconds: 10));

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw CloudApiException(
        _extractError(resp, 'No se pudo actualizar la configuración del tanque'),
        statusCode: resp.statusCode,
      );
    }
  }

  /// Envía un lote de eventos del `sync_outbox` vía Edge Function `sync-push`
  /// (con fallback automático al RPC `sync_push_batch`).
  Future<Map<String, dynamic>> pushBatch({
    required CloudSession session,
    required List<SyncOutboxEvent> events,
  }) async {
    final rpcEvents = events.map((e) => e.toRpcEvent()).toList();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final headers = _headers(
      session.supabaseAnonKey,
      accessToken: session.accessToken,
    );

    final edgeResp = await _client
        .post(
          Uri.parse('${session.supabaseUrl}/functions/v1/sync-push'),
          headers: headers,
          body: jsonEncode({
            'store_id': session.storeId,
            'client_now': nowIso,
            'events': rpcEvents,
          }),
        )
        .timeout(const Duration(seconds: 15));

    if (edgeResp.statusCode >= 200 && edgeResp.statusCode < 300) {
      return (jsonDecode(edgeResp.body) as Map<String, dynamic>);
    }

    // Fallback al RPC directo si la Edge Function todavía no se desplegó.
    if (edgeResp.statusCode == 404) {
      final rpcResp = await _client
          .post(
            Uri.parse('${session.supabaseUrl}/rest/v1/rpc/sync_push_batch'),
            headers: headers,
            body: jsonEncode({
              'p_store_id': session.storeId,
              'p_client_now': nowIso,
              'p_events': rpcEvents,
            }),
          )
          .timeout(const Duration(seconds: 15));

      if (rpcResp.statusCode >= 200 && rpcResp.statusCode < 300) {
        return (jsonDecode(rpcResp.body) as Map<String, dynamic>);
      }
      throw CloudApiException(
        _extractError(rpcResp, 'Error al sincronizar cambios'),
        statusCode: rpcResp.statusCode,
      );
    }

    throw CloudApiException(
      _extractError(edgeResp, 'Error al enviar cambios a la nube'),
      statusCode: edgeResp.statusCode,
    );
  }

  /// Descarga cambios incrementales del local desde [since].
  Future<Map<String, dynamic>> pullChanges({
    required CloudSession session,
    DateTime? since,
  }) async {
    final resp = await _client
        .post(
          Uri.parse('${session.supabaseUrl}/rest/v1/rpc/sync_pull_changes'),
          headers: _headers(
            session.supabaseAnonKey,
            accessToken: session.accessToken,
          ),
          body: jsonEncode({
            'p_store_id': session.storeId,
            'p_since': (since ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true))
                .toUtc()
                .toIso8601String(),
          }),
        )
        .timeout(const Duration(seconds: 15));

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw CloudApiException(
        _extractError(resp, 'Error al descargar cambios del local'),
        statusCode: resp.statusCode,
      );
    }
    return jsonDecode(resp.body) as Map<String, dynamic>;
  }

  /// Sube un archivo binario (foto de custodia o QR) al bucket privado de Supabase Storage.
  Future<bool> uploadStorageBytes({
    required CloudSession session,
    required String bucket,
    required String objectPath,
    required Uint8List bytes,
    String contentType = 'image/jpeg',
  }) async {
    try {
      final resp = await _client
          .post(
            Uri.parse('${session.supabaseUrl}/storage/v1/object/$bucket/$objectPath'),
            headers: {
              'apikey': session.supabaseAnonKey,
              'Authorization': 'Bearer ${session.accessToken}',
              'Content-Type': contentType,
              'x-upsert': 'true',
            },
            body: bytes,
          )
          .timeout(const Duration(seconds: 20));
      return resp.statusCode >= 200 && resp.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  /// Descarga un archivo binario desde un bucket privado de Supabase Storage.
  Future<Uint8List?> downloadStorageBytes({
    required CloudSession session,
    required String bucket,
    required String objectPath,
  }) async {
    try {
      final resp = await _client
          .get(
            Uri.parse(
              '${session.supabaseUrl}/storage/v1/object/authenticated/$bucket/$objectPath',
            ),
            headers: {
              'apikey': session.supabaseAnonKey,
              'Authorization': 'Bearer ${session.accessToken}',
            },
          )
          .timeout(const Duration(seconds: 20));
      if (resp.statusCode == 200) return resp.bodyBytes;
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Elimina un archivo en Supabase Storage (Garbage Collection en la nube).
  Future<void> deleteStorageObject({
    required CloudSession session,
    required String bucket,
    required String objectPath,
  }) async {
    try {
      await _client
          .delete(
            Uri.parse('${session.supabaseUrl}/storage/v1/object/$bucket/$objectPath'),
            headers: {
              'apikey': session.supabaseAnonKey,
              'Authorization': 'Bearer ${session.accessToken}',
            },
          )
          .timeout(const Duration(seconds: 10));
    } catch (_) {}
  }
}
