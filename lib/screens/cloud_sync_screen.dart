import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../app/app_state.dart';
import '../app/app_theme.dart';
import '../models/cloud_sync.dart';
import '../services/supabase_cloud_client.dart';
import '../services/whatsapp_service.dart';
import '../widgets/coach_mark_tour.dart';

/// Pantalla de gestión de Fase 2:
/// - Conexión a Supabase (URL + Anon Key),
/// - Registro e inicio de sesión por **correo o nombre de usuario**,
/// - Creación de local (Administrador) o unión por código de 6 caracteres,
/// - Migración inicial de datos locales, sincronización manual y panel de equipo.
class CloudSyncScreen extends StatefulWidget {
  const CloudSyncScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<CloudSyncScreen> createState() => _CloudSyncScreenState();
}

class _CloudSyncScreenState extends State<CloudSyncScreen> {
  late final TextEditingController _urlCtrl;
  late final TextEditingController _anonKeyCtrl;
  final _identifierCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _usernameCtrl = TextEditingController();
  final _displayNameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _storeNameCtrl = TextEditingController(text: 'H2O Live');
  final _inviteCodeCtrl = TextEditingController();
  final GlobalKey _authCardGuideKey = GlobalKey();
  final GlobalKey _storeOnboardingGuideKey = GlobalKey();
  final GlobalKey _syncStatusCardGuideKey = GlobalKey();
  final GlobalKey _teamCardGuideKey = GlobalKey();
  final GlobalKey _superAdminCardGuideKey = GlobalKey();
  final GlobalKey _signOutGuideKey = GlobalKey();

  bool _isSignUpMode = false;
  bool _isBusy = false;
  String? _errorText;
  StoreInviteInfo? _latestInvite;
  CloudRole _inviteRole = CloudRole.operator;

  @override
  void initState() {
    super.initState();
    final session = widget.appState.cloudSession;
    _urlCtrl = TextEditingController(
      text: (session?.supabaseUrl.isNotEmpty ?? false)
          ? session!.supabaseUrl
          : SupabaseCloudClient.defaultUrl,
    );
    _anonKeyCtrl = TextEditingController(
      text: (session?.supabaseAnonKey.isNotEmpty ?? false)
          ? session!.supabaseAnonKey
          : SupabaseCloudClient.defaultAnonKey,
    );
    if (widget.appState.isCloudConnected) {
      widget.appState.refreshStoreMembers();
    }
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _anonKeyCtrl.dispose();
    _identifierCtrl.dispose();
    _emailCtrl.dispose();
    _usernameCtrl.dispose();
    _displayNameCtrl.dispose();
    _passwordCtrl.dispose();
    _storeNameCtrl.dispose();
    _inviteCodeCtrl.dispose();
    super.dispose();
  }

  Future<void> _runBusy(Future<void> Function() action) async {
    if (_isBusy) return;
    setState(() {
      _isBusy = true;
      _errorText = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) {
        setState(() => _errorText = e.toString());
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _submitAuth() async {
    final url = _urlCtrl.text.trim();
    final key = _anonKeyCtrl.text.trim();
    if (url.isEmpty || key.isEmpty) {
      setState(
        () => _errorText =
            'Configura primero la URL y la Anon Key de tu proyecto Supabase.',
      );
      return;
    }
    final password = _passwordCtrl.text;
    if (password.length < 6) {
      setState(
        () => _errorText = 'La contraseña debe tener al menos 6 caracteres.',
      );
      return;
    }

    await _runBusy(() async {
      if (_isSignUpMode) {
        final email = _emailCtrl.text.trim();
        final username = _usernameCtrl.text.trim().toLowerCase();
        if (!email.contains('@')) {
          throw const CloudApiException('Ingresa un correo electrónico válido.');
        }
        if (!RegExp(r'^[a-z0-9_.-]{3,30}$').hasMatch(username)) {
          throw const CloudApiException(
            'El usuario debe tener 3–30 caracteres (letras minúsculas, números, ., _ o -).',
          );
        }
        await widget.appState.signUpCloud(
          supabaseUrl: url,
          supabaseAnonKey: key,
          email: email,
          username: username,
          displayName: _displayNameCtrl.text.trim(),
          password: password,
        );
      } else {
        final id = _identifierCtrl.text.trim();
        if (id.isEmpty) {
          throw const CloudApiException(
            'Ingresa tu correo electrónico o nombre de usuario.',
          );
        }
        await widget.appState.signInCloud(
          supabaseUrl: url,
          supabaseAnonKey: key,
          identifier: id,
          password: password,
        );
      }
    });
  }

  void _launchGuide() {
    if (!mounted) return;
    showCoachMarkTour(
      context,
      sectionTitle: 'Nube',
      steps: [
        CoachMarkStep(
          targetKey: _authCardGuideKey,
          icon: Icons.login_rounded,
          title: 'Acceso con correo o @usuario',
          description:
              'Inicia sesión o crea tu cuenta. Luego podrás crear un local nuevo (como Superadministrador) o unirte a uno existente con un código de 6 caracteres.',
        ),
        CoachMarkStep(
          targetKey: _storeOnboardingGuideKey,
          icon: Icons.store_mall_directory_outlined,
          title: 'Crear o unirte a un local',
          description:
              'Si eres el dueño, crea tu local y serás Superadministrador. Si te invitaron, ingresa el código de 6 caracteres debajo.',
        ),
        CoachMarkStep(
          targetKey: _syncStatusCardGuideKey,
          icon: Icons.bolt_rounded,
          title: 'Estado en tiempo real y sincronización',
          description:
              'Los cambios de otros teléfonos llegan solos por tiempo real. Si trabajas sin internet, todo queda en cola y sube al reconectar.',
        ),
        CoachMarkStep(
          targetKey: _teamCardGuideKey,
          icon: Icons.groups_outlined,
          title: 'Equipo y jerarquía de roles',
          description:
              'Superadmin controla roles (Admin ↔ Operador) y puede expulsar a cualquiera. Admin puede invitar y expulsar Operadores.',
        ),
        CoachMarkStep(
          targetKey: _superAdminCardGuideKey,
          icon: Icons.verified_user_outlined,
          title: 'Traspaso seguro de Superadmin (15 min)',
          description:
              'Solo puedes ceder el puesto a un Administrador activo validando contraseña + @usuario; el receptor tiene 15 minutos para aceptar con su clave.',
        ),
        CoachMarkStep(
          targetKey: _signOutGuideKey,
          icon: Icons.logout_rounded,
          title: 'Cierre de sesión seguro',
          description:
              'Para Operadores borra obligatoriamente todos los datos comerciales y fotos del teléfono. Para Admin/Superadmin pregunta si conservar copia o limpiar.',
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = H2oColors.of(context);
    return AnimatedBuilder(
      animation: widget.appState,
      builder: (context, _) {
        final session = widget.appState.cloudSession;
        final isAuthenticated = session?.isAuthenticated == true;
        final hasStore = session?.hasActiveStore == true;

        return Scaffold(
          appBar: AppBar(
            title: const Text('Nube y Multiusuario'),
            actions: [
              IconButton(
                key: const Key('btn_cloud_sync_help'),
                tooltip: 'Guía interactiva de Nube y Multiusuario',
                icon: const Icon(Icons.help_outline_rounded),
                onPressed: _launchGuide,
              ),
            ],
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(1),
              child: Divider(height: 1, color: tokens.border),
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            children: [
              if (_errorText != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: tokens.danger.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: tokens.danger),
                  ),
                  child: Text(
                    _errorText!,
                    style: TextStyle(
                      color: tokens.ink,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
              if (!isAuthenticated)
                _buildAuthView(context, tokens)
              else if (!hasStore)
                _buildStoreOnboardingView(context, tokens, session!)
              else
                _buildConnectedDashboard(context, tokens, session!),
            ],
          ),
        );
      },
    );
  }

  Widget _buildAuthView(BuildContext context, H2oColors tokens) {
    final isEmbedded = SupabaseCloudClient.hasCompiledConfig;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!isEmbedded) ...[
          Card(
            child: ExpansionTile(
              initiallyExpanded: false,
              shape: const Border(),
              collapsedShape: const Border(),
              leading: Icon(Icons.dns_outlined, color: tokens.primary),
              title: const Text(
                'Configuración de servidor (solo desarrollo)',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
              ),
              subtitle: Text(
                _urlCtrl.text.trim().isNotEmpty
                    ? _urlCtrl.text.trim()
                    : 'Compila con --dart-define para ocultarlo en producción',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: tokens.muted),
              ),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                TextField(
                  key: const Key('field_supabase_url'),
                  controller: _urlCtrl,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'Supabase Project URL',
                    hintText: 'https://xxxxxxxxxxxx.supabase.co',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('field_supabase_anon_key'),
                  controller: _anonKeyCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Supabase Publishable / Anon Key',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
        Card(
          key: _authCardGuideKey,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: false, label: Text('Iniciar sesión')),
                    ButtonSegment(value: true, label: Text('Crear cuenta')),
                  ],
                  selected: {_isSignUpMode},
                  onSelectionChanged: (sel) => setState(() {
                    _isSignUpMode = sel.first;
                    _errorText = null;
                  }),
                ),
                const SizedBox(height: 14),
                if (!_isSignUpMode) ...[
                  TextField(
                    key: const Key('field_login_identifier'),
                    controller: _identifierCtrl,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Correo o nombre de usuario',
                      hintText: 'ej. gustavo o correo@ejemplo.com',
                      prefixIcon: Icon(Icons.person_outline_rounded),
                    ),
                  ),
                ] else ...[
                  TextField(
                    controller: _emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Correo electrónico',
                      prefixIcon: Icon(Icons.email_outlined),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _usernameCtrl,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Nombre de usuario (sin espacios)',
                      hintText: 'ej. gustavo_h2o',
                      prefixIcon: Icon(Icons.alternate_email_rounded),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _displayNameCtrl,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Nombre visible (opcional)',
                      prefixIcon: Icon(Icons.badge_outlined),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                TextField(
                  key: const Key('field_login_password'),
                  controller: _passwordCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Contraseña',
                    prefixIcon: Icon(Icons.lock_outline_rounded),
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 48,
                  child: FilledButton(
                    key: const Key('btn_cloud_auth_submit'),
                    onPressed: _isBusy ? null : _submitAuth,
                    child: _isBusy
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: Colors.white,
                            ),
                          )
                        : Text(
                            _isSignUpMode ? 'Crear cuenta' : 'Iniciar sesión',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStoreOnboardingView(
    BuildContext context,
    H2oColors tokens,
    CloudSession session,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          key: _storeOnboardingGuideKey,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: tokens.refillTint,
                  child: Icon(Icons.person_rounded, color: tokens.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        session.displayName?.isNotEmpty == true
                            ? session.displayName!
                            : (session.username ?? 'Cuenta conectada'),
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: tokens.ink,
                        ),
                      ),
                      Text(
                        '${session.username != null ? '@${session.username} · ' : ''}${session.email ?? ''}',
                        style: TextStyle(fontSize: 12, color: tokens.muted),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: _isBusy
                      ? null
                      : () => _runBusy(widget.appState.signOutCloud),
                  child: const Text('Salir'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Crear mi local (Administrador)',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: tokens.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Quedarás como administrador, podrás invitar operadores y recibir alertas remotas de agua cruda.',
                  style: TextStyle(fontSize: 12.5, color: tokens.muted),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _storeNameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nombre del local',
                    hintText: 'Ej. H2O Live Barquisimeto',
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 46,
                  child: FilledButton.icon(
                    onPressed: _isBusy
                        ? null
                        : () => _runBusy(() async {
                            await widget.appState.createCloudStore(
                              _storeNameCtrl.text,
                            );
                          }),
                    icon: const Icon(Icons.storefront_rounded),
                    label: const Text('Crear local en la nube'),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Unirme a un local existente',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: tokens.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Pide al administrador el código de invitación de 6 caracteres.',
                  style: TextStyle(fontSize: 12.5, color: tokens.muted),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _inviteCodeCtrl,
                  textCapitalization: TextCapitalization.characters,
                  maxLength: 6,
                  decoration: const InputDecoration(
                    labelText: 'Código de invitación',
                    hintText: 'Ej. H2O7K9',
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 46,
                  child: OutlinedButton.icon(
                    onPressed: _isBusy
                        ? null
                        : () => _runBusy(() async {
                            if (_inviteCodeCtrl.text.trim().length < 4) {
                              throw const CloudApiException(
                                'Ingresa el código de 6 caracteres.',
                              );
                            }
                            await widget.appState.joinCloudStore(
                              _inviteCodeCtrl.text,
                            );
                          }),
                    icon: const Icon(Icons.group_add_outlined),
                    label: const Text('Unirme con código'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildConnectedDashboard(
    BuildContext context,
    H2oColors tokens,
    CloudSession session,
  ) {
    final pending = widget.appState.pendingSyncCount;
    final syncing = widget.appState.isSyncingCloud;
    final members = widget.appState.storeMembers;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Tarjeta de estado del local y sincronización
        Card(
          key: _syncStatusCardGuideKey,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      pending == 0
                          ? Icons.cloud_done_rounded
                          : Icons.cloud_upload_rounded,
                      color: pending == 0
                          ? tokens.success
                          : tokens.warningBorder,
                      size: 26,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            session.storeName ?? 'Local conectado',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: tokens.ink,
                            ),
                          ),
                          Text(
                            '${session.role.label} · ${session.username != null ? '@${session.username}' : session.email ?? ''}',
                            style: TextStyle(fontSize: 12, color: tokens.muted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  pending == 0
                      ? 'Todo sincronizado con la nube.'
                      : '$pending ${pending == 1 ? 'cambio pendiente' : 'cambios pendientes'} por subir (modo offline-first).',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: pending == 0 ? tokens.success : tokens.warningBorder,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Icon(
                      widget.appState.isRealtimeConnected
                          ? Icons.bolt_rounded
                          : Icons.sync_rounded,
                      size: 14,
                      color: widget.appState.isRealtimeConnected
                          ? tokens.success
                          : tokens.muted,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        widget.appState.isRealtimeConnected
                            ? 'Tiempo real activo (actualiza solo al detectar cambios del local)'
                            : 'Sincronización automática por cambios y al abrir',
                        style: TextStyle(fontSize: 11.5, color: tokens.muted),
                      ),
                    ),
                  ],
                ),
                if (session.lastPulledAt != null)
                  Text(
                    'Última sincronización: ${DateFormat('dd/MM/yyyy HH:mm').format(session.lastPulledAt!.toLocal())}',
                    style: TextStyle(fontSize: 12, color: tokens.muted),
                  ),
                if (widget.appState.lastSyncError != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Último aviso: ${widget.appState.lastSyncError}',
                    style: TextStyle(fontSize: 12, color: tokens.danger),
                  ),
                ],
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: FilledButton.icon(
                    onPressed: syncing
                        ? null
                        : () async {
                            final res = await widget.appState.syncWithCloud();
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  res.isSuccess
                                      ? 'Sincronizado: ↑ ${res.pushedCount} enviados · ↓ ${res.pulledCount} recibidos.'
                                      : 'Sin conexión o error: ${res.errorMessage}',
                                ),
                              ),
                            );
                          },
                    icon: syncing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.sync_rounded),
                    label: Text(
                      syncing ? 'Sincronizando...' : 'Sincronizar ahora',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        // Migración inicial de datos locales (solo al crear un local nuevo con datos locales previos)
        if (!session.initialUploadDone &&
            session.isAdmin &&
            widget.appState.hasLocalDataToMigrate) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: tokens.warningBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: tokens.warningBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Subir tus datos locales actuales',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: tokens.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Migra tus clientes, ventas, fiados, QR de Pago Móvil y tanques actuales de este teléfono hacia la nube sin perder ningún registro.',
                  style: TextStyle(fontSize: 12.5, color: tokens.muted),
                ),
                const SizedBox(height: 10),
                FilledButton.tonalIcon(
                  onPressed: _isBusy
                      ? null
                      : () => _runBusy(() async {
                          final res = await widget.appState
                              .uploadInitialLocalDataToCloud();
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                res.isSuccess
                                    ? 'Datos locales migrados a la nube (↑ ${res.pushedCount} eventos).'
                                    : 'Error al migrar: ${res.errorMessage}',
                              ),
                            ),
                          );
                        }),
                  icon: const Icon(Icons.cloud_upload_outlined),
                  label: const Text('Subir datos locales ahora'),
                ),
              ],
            ),
          ),
        ],

        // Panel exclusivo de Administrador (invitaciones y permisos)
        if (session.isAdmin) ...[
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Administración del local',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: tokens.ink,
                    ),
                  ),
                  const SizedBox(height: 10),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Permitir a operadores eliminar deudas',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Siempre queda registrado en auditoría quién eliminó cada deuda',
                      style: TextStyle(fontSize: 12),
                    ),
                    value: session.allowOperatorDeleteDebt,
                    onChanged: _isBusy
                        ? null
                        : (v) => _runBusy(
                            () => widget.appState.setAllowOperatorDeleteDebt(v),
                          ),
                  ),
                  const Divider(height: 20),
                  Text(
                    'Invitar nuevo miembro',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: tokens.ink,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<CloudRole>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: CloudRole.operator,
                        label: Text('Operador'),
                      ),
                      ButtonSegment(
                        value: CloudRole.admin,
                        label: Text('Administrador'),
                      ),
                    ],
                    selected: {_inviteRole},
                    onSelectionChanged: (sel) =>
                        setState(() => _inviteRole = sel.first),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _isBusy
                        ? null
                        : () => _runBusy(() async {
                            final invite = await widget.appState
                                .createStoreInvite(role: _inviteRole);
                            if (mounted) setState(() => _latestInvite = invite);
                          }),
                    icon: const Icon(Icons.vpn_key_outlined, size: 18),
                    label: const Text('Generar código de invitación (24h)'),
                  ),
                  if (_latestInvite != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: tokens.refillTint,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: tokens.primary),
                      ),
                      child: Column(
                        children: [
                          Text(
                            _latestInvite!.code,
                            style: TextStyle(
                              fontSize: 26,
                              letterSpacing: 4,
                              fontWeight: FontWeight.w900,
                              color: tokens.primary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Rol: ${_latestInvite!.role.label} · Válido 24 horas',
                            style: TextStyle(fontSize: 12, color: tokens.muted),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              OutlinedButton.icon(
                                onPressed: () async {
                                  await Clipboard.setData(
                                    ClipboardData(text: _latestInvite!.code),
                                  );
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text('Código copiado.'),
                                      ),
                                    );
                                  }
                                },
                                icon: const Icon(Icons.copy_rounded, size: 16),
                                label: const Text('Copiar'),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.tonalIcon(
                                onPressed: () {
                                  WhatsAppService.sendToWhatsApp(
                                    message:
                                        'Únete a *${session.storeName ?? 'H2O Live'}* como *${_latestInvite!.role.label}* usando este código en Nube y Multiusuario: *${_latestInvite!.code}* (válido por 24h).',
                                    rawPhone: '',
                                  );
                                },
                                icon: const Icon(Icons.send_rounded, size: 16),
                                label: const Text('WhatsApp'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],

        // Solicitud pendiente de traspaso de Superadministrador (expira en 15 minutos)
        if (widget.appState.pendingOwnershipTransfer != null &&
            widget.appState.pendingOwnershipTransfer!.isPending) ...[
          const SizedBox(height: 14),
          _buildPendingTransferCard(
            context,
            tokens,
            session,
            widget.appState.pendingOwnershipTransfer!,
          ),
        ],

        // Equipo conectado al local (con gestión jerárquica de roles y expulsión)
        if (members.isNotEmpty) ...[
          const SizedBox(height: 14),
          Card(
            key: _teamCardGuideKey,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Equipo del local (${members.length})',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: tokens.ink,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final m in members)
                    _buildMemberRow(context, tokens, session, m),
                ],
              ),
            ),
          ),
        ],

        // Tarjeta exclusiva de Superadministrador: traspaso seguro de propiedad (15 min)
        if (session.isSuperAdmin) ...[
          const SizedBox(height: 14),
          Card(
            key: _superAdminCardGuideKey,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.verified_user_outlined,
                        color: tokens.primary,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Propiedad del local (Superadministrador)',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: tokens.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Puedes renunciar a tu puesto de Superadministrador y traspasarlo únicamente a un Administrador activo. Se validará tu contraseña, el @usuario destino y el receptor tendrá 15 minutos para aceptar con su clave.',
                    style: TextStyle(fontSize: 12, color: tokens.muted),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    key: const Key('btn_transfer_superadmin'),
                    onPressed: _isBusy
                        ? null
                        : () => _openTransferOwnershipFlow(context, members),
                    icon: const Icon(Icons.swap_horizontal_circle_outlined),
                    label: const Text('Transferir puesto de Superadmin'),
                  ),
                ],
              ),
            ),
          ),
        ],

        const SizedBox(height: 18),
        Container(
          key: _signOutGuideKey,
          child: OutlinedButton.icon(
            key: const Key('btn_cloud_sign_out'),
            onPressed: _isBusy
                ? null
                : () => _confirmSignOut(context, session),
            style: OutlinedButton.styleFrom(foregroundColor: tokens.danger),
            icon: const Icon(Icons.logout_rounded),
            label: Text(
              session.role == CloudRole.operator
                  ? 'Cerrar sesión (limpia datos locales)'
                  : 'Cerrar sesión de nube',
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPendingTransferCard(
    BuildContext context,
    H2oColors tokens,
    CloudSession session,
    OwnershipTransferInfo transfer,
  ) {
    final isReceiver = transfer.toUserId == session.userId;
    final minsLeft = transfer.remainingTime.inMinutes.clamp(1, 15);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.warningBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.warningBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.timer_outlined,
                color: tokens.warningBorder,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isReceiver
                      ? 'Solicitud para ser Superadministrador'
                      : 'Traspaso de Superadmin pendiente',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: tokens.ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            isReceiver
                ? 'El dueño actual (@${transfer.fromUsername ?? 'dueño'}) quiere transferirte la propiedad del local. Expira en ~$minsLeft min.'
                : 'Esperando aceptación de @${transfer.toUsername ?? 'administrador'} con su contraseña. Expira en ~$minsLeft min.',
            style: TextStyle(fontSize: 12.5, color: tokens.muted),
          ),
          const SizedBox(height: 10),
          if (isReceiver)
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _isBusy
                        ? null
                        : () => _runBusy(
                            () => widget.appState.cancelOwnershipTransfer(
                              transfer.id,
                            ),
                          ),
                    child: const Text('Rechazar'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    onPressed: _isBusy
                        ? null
                        : () => _openAcceptTransferDialog(context, transfer),
                    child: const Text('Aceptar'),
                  ),
                ),
              ],
            )
          else
            OutlinedButton.icon(
              onPressed: _isBusy
                  ? null
                  : () => _runBusy(
                      () => widget.appState.cancelOwnershipTransfer(
                        transfer.id,
                      ),
                    ),
              icon: const Icon(Icons.cancel_outlined, size: 18),
              label: const Text('Cancelar traspaso'),
            ),
        ],
      ),
    );
  }

  Widget _buildMemberRow(
    BuildContext context,
    H2oColors tokens,
    CloudSession session,
    StoreMemberInfo m,
  ) {
    final isSelf = m.userId == session.userId;
    final canManageRole =
        session.isSuperAdmin && !isSelf && m.role != CloudRole.superadmin;
    final canExpel =
        !isSelf &&
        m.role != CloudRole.superadmin &&
        (session.isSuperAdmin ||
            (session.isAdmin && m.role == CloudRole.operator));

    final roleIcon = switch (m.role) {
      CloudRole.superadmin => Icons.workspace_premium_outlined,
      CloudRole.admin => Icons.admin_panel_settings_outlined,
      CloudRole.operator => Icons.person_outline_rounded,
    };

    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(roleIcon, color: tokens.primary),
      title: Text(
        '${m.displayName.isNotEmpty ? m.displayName : m.username}${isSelf ? ' (Tú)' : ''}',
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: Text('@${m.username} · ${m.role.label}'),
      trailing: (canManageRole || canExpel)
          ? PopupMenuButton<String>(
              tooltip: 'Opciones de miembro',
              onSelected: (action) => _handleMemberAction(context, m, action),
              itemBuilder: (_) => [
                if (canManageRole && m.role == CloudRole.operator)
                  const PopupMenuItem(
                    value: 'promote',
                    child: Text('Ascender a Administrador'),
                  ),
                if (canManageRole && m.role == CloudRole.admin)
                  const PopupMenuItem(
                    value: 'demote',
                    child: Text('Cambiar a Operador'),
                  ),
                if (canExpel)
                  PopupMenuItem(
                    value: 'expel',
                    child: Text(
                      'Expulsar del local',
                      style: TextStyle(color: tokens.danger),
                    ),
                  ),
              ],
            )
          : null,
    );
  }

  Future<void> _handleMemberAction(
    BuildContext context,
    StoreMemberInfo member,
    String action,
  ) async {
    if (action == 'promote' || action == 'demote') {
      final targetRole =
          action == 'promote' ? CloudRole.admin : CloudRole.operator;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            action == 'promote'
                ? 'Ascender a Administrador'
                : 'Cambiar a Operador',
          ),
          content: Text(
            '¿Confirmas cambiar el rol de @${member.username} a ${targetRole.label}?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Confirmar'),
            ),
          ],
        ),
      );
      if (ok == true) {
        await _runBusy(
          () => widget.appState.updateStoreMemberRole(
            targetUserId: member.userId,
            newRole: targetRole,
          ),
        );
      }
    } else if (action == 'expel') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Expulsar del local'),
          content: Text(
            '¿Seguro que deseas expulsar a @${member.username} (${member.role.label})? '
            'Perderá el acceso y los datos del local se limpiarán en su teléfono.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: H2oColors.of(ctx).danger,
              ),
              child: const Text('Expulsar'),
            ),
          ],
        ),
      );
      if (ok == true) {
        await _runBusy(() => widget.appState.removeStoreMember(member.userId));
      }
    }
  }

  Future<void> _openTransferOwnershipFlow(
    BuildContext context,
    List<StoreMemberInfo> members,
  ) async {
    final eligibleAdmins = members
        .where(
          (m) =>
              m.role == CloudRole.admin &&
              m.userId != widget.appState.cloudSession?.userId,
        )
        .toList();

    if (eligibleAdmins.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Primero debes tener al menos otro miembro con rol Administrador para transferirle el puesto.',
          ),
        ),
      );
      return;
    }

    final result = await showDialog<({String targetUserId, String password})>(
      context: context,
      builder: (_) =>
          _RequestOwnershipTransferDialog(eligibleAdmins: eligibleAdmins),
    );
    if (result == null) return;

    await _runBusy(() async {
      await widget.appState.requestOwnershipTransfer(
        targetUserId: result.targetUserId,
        currentPassword: result.password,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Solicitud enviada. El Administrador elegido tiene 15 minutos para aceptarla.',
            ),
          ),
        );
      }
    });
  }

  Future<void> _openAcceptTransferDialog(
    BuildContext context,
    OwnershipTransferInfo transfer,
  ) async {
    final password = await showDialog<String>(
      context: context,
      builder: (_) => _PasswordConfirmDialog(
        title: 'Aceptar rol de Superadministrador',
        message:
            'Ingresa tu contraseña actual para confirmar que asumes la propiedad total del local (el dueño anterior pasará a ser Administrador).',
        confirmLabel: 'Confirmar traspaso',
      ),
    );
    if (password == null || password.isEmpty) return;

    await _runBusy(() async {
      await widget.appState.acceptOwnershipTransfer(
        transferId: transfer.id,
        currentPassword: password,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('¡Ahora eres el Superadministrador del local!'),
          ),
        );
      }
    });
  }

  Future<void> _confirmSignOut(
    BuildContext context,
    CloudSession session,
  ) async {
    if (session.role == CloudRole.operator) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Cerrar sesión de Operador'),
          content: const Text(
            'Por seguridad del negocio, al cerrar sesión como Operador se borrarán todos los clientes, ventas, pendientes, fotos y datos del local en este teléfono.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: H2oColors.of(ctx).danger,
              ),
              child: const Text('Cerrar y limpiar'),
            ),
          ],
        ),
      );
      if (confirmed == true) {
        await _runBusy(
          () => widget.appState.signOutCloud(wipeLocalData: true),
        );
      }
      return;
    }

    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cerrar sesión'),
        content: const Text(
          '¿Deseas limpiar también los datos del local en este teléfono (recomendado si compartes el dispositivo) o conservar una copia local?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('Cancelar'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop('keep'),
            child: const Text('Conservar copia'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop('wipe'),
            style: FilledButton.styleFrom(
              backgroundColor: H2oColors.of(ctx).danger,
            ),
            child: const Text('Cerrar y limpiar'),
          ),
        ],
      ),
    );
    if (choice == 'wipe') {
      await _runBusy(() => widget.appState.signOutCloud(wipeLocalData: true));
    } else if (choice == 'keep') {
      await _runBusy(() => widget.appState.signOutCloud(wipeLocalData: false));
    }
  }
}

class _RequestOwnershipTransferDialog extends StatefulWidget {
  const _RequestOwnershipTransferDialog({required this.eligibleAdmins});

  final List<StoreMemberInfo> eligibleAdmins;

  @override
  State<_RequestOwnershipTransferDialog> createState() =>
      _RequestOwnershipTransferDialogState();
}

class _RequestOwnershipTransferDialogState
    extends State<_RequestOwnershipTransferDialog> {
  late StoreMemberInfo _selected;
  final _confirmUsernameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  String? _localError;

  @override
  void initState() {
    super.initState();
    _selected = widget.eligibleAdmins.first;
  }

  @override
  void dispose() {
    _confirmUsernameCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final typedUser = _confirmUsernameCtrl.text.trim().replaceFirst('@', '').toLowerCase();
    if (typedUser != _selected.username.toLowerCase()) {
      setState(
        () => _localError =
            'Escribe exactamente "${_selected.username}" para confirmar el destinatario.',
      );
      return;
    }
    if (_passwordCtrl.text.isEmpty) {
      setState(() => _localError = 'Ingresa tu contraseña actual.');
      return;
    }
    Navigator.of(context).pop((
      targetUserId: _selected.userId,
      password: _passwordCtrl.text,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = H2oColors.of(context);
    return AlertDialog(
      title: const Text('Transferir Superadministrador'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'El Administrador elegido tendrá 15 minutos para aceptar validando su contraseña. Al aceptar, tú pasarás a ser Administrador.',
              style: TextStyle(fontSize: 12.5, color: tokens.muted),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<StoreMemberInfo>(
              initialValue: _selected,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Administrador destino'),
              items: widget.eligibleAdmins
                  .map(
                    (a) => DropdownMenuItem(
                      value: a,
                      child: Text(
                        '${a.displayName.isNotEmpty ? a.displayName : a.username} (@${a.username})',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _selected = v);
              },
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _confirmUsernameCtrl,
              decoration: InputDecoration(
                labelText: 'Escribe "${_selected.username}" para confirmar',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _passwordCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Tu contraseña actual',
              ),
            ),
            if (_localError != null) ...[
              const SizedBox(height: 8),
              Text(
                _localError!,
                style: TextStyle(
                  fontSize: 12,
                  color: tokens.danger,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Enviar solicitud (15 min)'),
        ),
      ],
    );
  }
}

class _PasswordConfirmDialog extends StatefulWidget {
  const _PasswordConfirmDialog({
    required this.title,
    required this.message,
    required this.confirmLabel,
  });

  final String title;
  final String message;
  final String confirmLabel;

  @override
  State<_PasswordConfirmDialog> createState() => _PasswordConfirmDialogState();
}

class _PasswordConfirmDialogState extends State<_PasswordConfirmDialog> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.message, style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 12),
          TextField(
            controller: _ctrl,
            obscureText: true,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Tu contraseña actual'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_ctrl.text),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
