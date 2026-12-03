import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/cloud_sync.dart';

/// Cliente WebSocket ultraligero para **Supabase Realtime** (protocolo Phoenix v1.0.0)
/// construido únicamente con `dart:io`, sin dependencias externas.
///
/// Escucha eventos `postgres_changes` filtrados por `store_id` y notifica con debounce
/// para sincronizar automáticamente cuando **otro dispositivo** del local modifica datos.
class SupabaseRealtimeService {
  SupabaseRealtimeService({
    required this.onRemoteChange,
    this.debounceDuration = const Duration(milliseconds: 1500),
    this.heartbeatInterval = const Duration(seconds: 25),
    this.onConnectionChanged,
  });

  final void Function(String tableName) onRemoteChange;
  final void Function(bool connected)? onConnectionChanged;
  final Duration debounceDuration;
  final Duration heartbeatInterval;

  WebSocket? _socket;
  StreamSubscription<dynamic>? _subscription;
  Timer? _heartbeatTimer;
  Timer? _reconnectTimer;
  Timer? _debounceTimer;

  CloudSession? _activeSession;
  String? _pendingTable;
  DateTime? _suppressUntil;
  bool _intentionallyClosed = true;
  bool _isConnected = false;
  int _refCounter = 1;
  int _reconnectAttempt = 0;

  bool get isConnected => _isConnected;

  static Uri buildWebSocketUri({
    required String supabaseUrl,
    required String apiKey,
  }) {
    var base = supabaseUrl.trim();
    while (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    final wsBase = base.startsWith('https://')
        ? base.replaceFirst('https://', 'wss://')
        : base.startsWith('http://')
        ? base.replaceFirst('http://', 'ws://')
        : 'wss://$base';
    return Uri.parse('$wsBase/realtime/v1/websocket').replace(
      queryParameters: {
        'apikey': apiKey.trim(),
        'vsn': '1.0.0',
      },
    );
  }

  /// Construye el payload `phx_join` para suscribirse a los cambios del local [storeId].
  static Map<String, dynamic> buildJoinMessage({
    required String storeId,
    required String accessToken,
    required String ref,
  }) {
    return {
      'topic': 'realtime:h2o_store_$storeId',
      'event': 'phx_join',
      'payload': {
        'config': {
          'broadcast': {'self': false},
          'presence': {'key': ''},
          'postgres_changes': [
            {
              'event': '*',
              'schema': 'public',
              'table': 'stores',
              'filter': 'id=eq.$storeId',
            },
            {
              'event': '*',
              'schema': 'public',
              'table': 'tanks',
              'filter': 'store_id=eq.$storeId',
            },
            {
              'event': '*',
              'schema': 'public',
              'table': 'customers',
              'filter': 'store_id=eq.$storeId',
            },
            {
              'event': '*',
              'schema': 'public',
              'table': 'orders',
              'filter': 'store_id=eq.$storeId',
            },
            {
              'event': '*',
              'schema': 'public',
              'table': 'order_items',
              'filter': 'store_id=eq.$storeId',
            },
            {
              'event': '*',
              'schema': 'public',
              'table': 'order_payments',
              'filter': 'store_id=eq.$storeId',
            },
            {
              'event': '*',
              'schema': 'public',
              'table': 'store_members',
              'filter': 'store_id=eq.$storeId',
            },
            {
              'event': '*',
              'schema': 'public',
              'table': 'store_ownership_transfers',
              'filter': 'store_id=eq.$storeId',
            },
          ],
        },
        'access_token': accessToken,
      },
      'ref': ref,
    };
  }

  /// Parsea un frame JSON de Supabase Realtime y devuelve el nombre de la tabla
  /// si corresponde a un evento `postgres_changes`, o `null` si es heartbeat/control.
  static String? parseRemoteChangeTable(dynamic rawMessage) {
    if (rawMessage is! String || rawMessage.isEmpty) return null;
    try {
      final decoded = jsonDecode(rawMessage);
      if (decoded is! Map<String, dynamic>) return null;
      if (decoded['event'] != 'postgres_changes') return null;
      final payload = decoded['payload'];
      if (payload is Map<String, dynamic>) {
        final data = payload['data'];
        if (data is Map<String, dynamic> && data['table'] is String) {
          return data['table'] as String;
        }
        if (payload['table'] is String) {
          return payload['table'] as String;
        }
      }
      return 'store';
    } catch (_) {
      return null;
    }
  }

  /// Suprime ecos breves justo después de que ESTE teléfono envía un push propio.
  void suppressLocalEcho([Duration duration = const Duration(seconds: 3)]) {
    final until = DateTime.now().add(duration);
    if (_suppressUntil == null || until.isAfter(_suppressUntil!)) {
      _suppressUntil = until;
    }
  }

  /// Conecta (o actualiza token) el WebSocket Realtime para la sesión activa.
  Future<void> connect(CloudSession session) async {
    if (!session.hasActiveStore ||
        session.accessToken == null ||
        session.accessToken!.isEmpty) {
      await disconnect();
      return;
    }

    final sameStore =
        _activeSession?.storeId == session.storeId &&
        _activeSession?.supabaseUrl == session.supabaseUrl;
    _activeSession = session;
    _intentionallyClosed = false;

    if (sameStore && _isConnected && _socket != null) {
      _sendAccessTokenUpdate(session);
      return;
    }

    await _openSocket();
  }

  Future<void> _openSocket() async {
    final session = _activeSession;
    if (_intentionallyClosed || session == null || !session.hasActiveStore) {
      return;
    }

    await _closeSocketOnly();

    try {
      final uri = buildWebSocketUri(
        supabaseUrl: session.supabaseUrl,
        apiKey: session.supabaseAnonKey,
      );
      final ws = await WebSocket.connect(uri.toString()).timeout(
        const Duration(seconds: 10),
      );
      if (_intentionallyClosed) {
        await ws.close();
        return;
      }

      _socket = ws;
      _reconnectAttempt = 0;
      _setConnected(true);

      _subscription = ws.listen(
        _handleMessage,
        onError: (_) => _handleSocketClosed(),
        onDone: _handleSocketClosed,
        cancelOnError: true,
      );

      // Suscribirse al canal del local con el JWT del usuario
      _sendJson(
        buildJoinMessage(
          storeId: session.storeId!,
          accessToken: session.accessToken!,
          ref: _nextRef(),
        ),
      );

      _heartbeatTimer?.cancel();
      _heartbeatTimer = Timer.periodic(heartbeatInterval, (_) {
        _sendJson({
          'topic': 'phoenix',
          'event': 'heartbeat',
          'payload': const <String, dynamic>{},
          'ref': _nextRef(),
        });
      });
    } catch (_) {
      _setConnected(false);
      _scheduleReconnect();
    }
  }

  void _sendAccessTokenUpdate(CloudSession session) {
    if (session.storeId == null || session.accessToken == null) return;
    _sendJson({
      'topic': 'realtime:h2o_store_${session.storeId}',
      'event': 'access_token',
      'payload': {'access_token': session.accessToken},
      'ref': _nextRef(),
    });
  }

  void _handleMessage(dynamic raw) {
    final table = parseRemoteChangeTable(raw);
    if (table == null) return;

    final now = DateTime.now();
    if (_suppressUntil != null && now.isBefore(_suppressUntil!)) {
      return;
    }

    _pendingTable = table;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(debounceDuration, () {
      final triggeredTable = _pendingTable;
      _pendingTable = null;
      if (triggeredTable != null && !_intentionallyClosed) {
        onRemoteChange(triggeredTable);
      }
    });
  }

  void _handleSocketClosed() {
    _setConnected(false);
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    if (!_intentionallyClosed) {
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    if (_intentionallyClosed) return;
    _reconnectTimer?.cancel();
    _reconnectAttempt = (_reconnectAttempt + 1).clamp(1, 5);
    final delaySeconds = switch (_reconnectAttempt) {
      1 => 4,
      2 => 8,
      3 => 15,
      4 => 25,
      _ => 35,
    };
    _reconnectTimer = Timer(Duration(seconds: delaySeconds), () {
      if (!_intentionallyClosed) {
        unawaited(_openSocket());
      }
    });
  }

  void _sendJson(Map<String, dynamic> message) {
    final ws = _socket;
    if (ws == null) return;
    try {
      ws.add(jsonEncode(message));
    } catch (_) {}
  }

  String _nextRef() => '${_refCounter++}';

  void _setConnected(bool value) {
    if (_isConnected == value) return;
    _isConnected = value;
    onConnectionChanged?.call(value);
  }

  Future<void> _closeSocketOnly() async {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    await _subscription?.cancel();
    _subscription = null;
    try {
      await _socket?.close();
    } catch (_) {}
    _socket = null;
    _setConnected(false);
  }

  Future<void> disconnect() async {
    _intentionallyClosed = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _debounceTimer?.cancel();
    _debounceTimer = null;
    await _closeSocketOnly();
  }

  Future<void> dispose() async {
    await disconnect();
  }
}
