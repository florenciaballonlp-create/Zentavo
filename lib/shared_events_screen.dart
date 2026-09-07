import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart';
import 'dart:convert';
import 'dart:math';
import 'localization.dart';
import 'premium_screen.dart';
import 'payment_request_service.dart';
import 'payment_qr_widget.dart';
import 'firebase_shared_events_service.dart';
import 'event_chat_service.dart';
import 'event_notes_service.dart';

/// Modelo de datos para un evento compartido
class EventoCompartido {
  String id;
  String nombre;
  String descripcion;
  double presupuesto;
  DateTime fechaInicio;
  DateTime? fechaFin;
  List<Participante> participantes;
  List<GastoCompartido> gastos;
  String colorHex;
  String codigoCompartir;

  EventoCompartido({
    required this.id,
    required this.nombre,
    this.descripcion = '',
    required this.presupuesto,
    required this.fechaInicio,
    this.fechaFin,
    required this.participantes,
    required this.gastos,
    this.colorHex = 'FF6366F1',
    required this.codigoCompartir,
  });

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'nombre': nombre,
      'descripcion': descripcion,
      'presupuesto': presupuesto,
      'fechaInicio': fechaInicio.toIso8601String(),
      'fechaFin': fechaFin?.toIso8601String(),
      'participantes': participantes.map((p) => p.toJson()).toList(),
      'gastos': gastos.map((g) => g.toJson()).toList(),
      'colorHex': colorHex,
      'codigoCompartir': codigoCompartir,
    };
  }

  factory EventoCompartido.fromJson(Map<String, dynamic> json) {
    return EventoCompartido(
      id: json['id'],
      nombre: json['nombre'],
      descripcion: json['descripcion'] ?? '',
      presupuesto: (json['presupuesto'] as num).toDouble(),
      fechaInicio: DateTime.parse(json['fechaInicio']),
      fechaFin: json['fechaFin'] != null ? DateTime.parse(json['fechaFin']) : null,
      participantes: (json['participantes'] as List)
          .map((p) => Participante.fromJson(p))
          .toList(),
      gastos: (json['gastos'] as List)
          .map((g) => GastoCompartido.fromJson(g))
          .toList(),
      colorHex: json['colorHex'] ?? 'FF6366F1',
      codigoCompartir: json['codigoCompartir'],
    );
  }

  double get totalGastado {
    return gastos.fold(0.0, (sum, gasto) => sum + gasto.monto);
  }

  double get saldoRestante {
    return presupuesto - totalGastado;
  }

  double get porcentajeGastado {
    return presupuesto > 0 ? (totalGastado / presupuesto * 100) : 0;
  }
}

/// Modelo de participante en un evento
class Participante {
  String id;
  String nombre;
  String? avatar;
  bool esYo;

  Participante({
    required this.id,
    required this.nombre,
    this.avatar,
    this.esYo = false,
  });

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'nombre': nombre,
      'avatar': avatar,
      'esYo': esYo,
    };
  }

  factory Participante.fromJson(Map<String, dynamic> json) {
    return Participante(
      id: json['id'],
      nombre: json['nombre'],
      avatar: json['avatar'],
      esYo: json['esYo'] ?? false,
    );
  }
}

/// Modelo de gasto compartido
class GastoCompartido {
  String id;
  String titulo;
  double monto;
  String categoria;
  String participanteId;
  DateTime fecha;
  String? notas;
  String? recibo; // Path a imagen de recibo (opcional)

  GastoCompartido({
    required this.id,
    required this.titulo,
    required this.monto,
    required this.categoria,
    required this.participanteId,
    required this.fecha,
    this.notas,
    this.recibo,
  });

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'titulo': titulo,
      'monto': monto,
      'categoria': categoria,
      'participanteId': participanteId,
      'fecha': fecha.toIso8601String(),
      'notas': notas,
      'recibo': recibo,
    };
  }

  factory GastoCompartido.fromJson(Map<String, dynamic> json) {
    return GastoCompartido(
      id: json['id'],
      titulo: json['titulo'],
      monto: (json['monto'] as num).toDouble(),
      categoria: json['categoria'],
      participanteId: json['participanteId'],
      fecha: DateTime.parse(json['fecha']),
      notas: json['notas'],
      recibo: json['recibo'],
    );
  }
}

/// Pantalla principal de Eventos Compartidos
class EventosCompartidosScreen extends StatefulWidget {
  final AppStrings strings;
  final AppCurrency currency;

  const EventosCompartidosScreen({
    Key? key,
    required this.strings,
    required this.currency,
  }) : super(key: key);

  @override
  State<EventosCompartidosScreen> createState() => _EventosCompartidosScreenState();
}

class _EventosCompartidosScreenState extends State<EventosCompartidosScreen> {
  List<EventoCompartido> _eventos = [];
  late SharedPreferences _prefs;
  bool _isPremium = false;
  static const int _maxEventosGratis = 5;
  static const String _eventTokenPrefix = 'ZENTAVO_EVT:';
  final FirebaseSharedEventsService _firebaseEventsService = FirebaseSharedEventsService();
  final EventChatService _eventChatService = EventChatService();
  final EventNotesService _eventNotesService = EventNotesService();

  String _tr({
    required String es,
    String? en,
    String? pt,
    String? it,
    String? zh,
    String? ja,
  }) {
    switch (widget.strings.language) {
      case AppLanguage.english:
        return en ?? es;
      case AppLanguage.portuguese:
        return pt ?? es;
      case AppLanguage.italian:
        return it ?? es;
      case AppLanguage.chinese:
        return zh ?? es;
      case AppLanguage.japanese:
        return ja ?? es;
      case AppLanguage.spanish:
        return es;
    }
  }

  @override
  void initState() {
    super.initState();
    _cargarEventos();
    _checkPremiumStatus();
  }
  
  Future<void> _checkPremiumStatus() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _isPremium = prefs.getBool('is_premium') ?? false;
    });
  }

  Future<void> _cargarEventos() async {
    _prefs = await SharedPreferences.getInstance();
    final eventosJson = _prefs.getString('eventos_compartidos');
    if (eventosJson != null) {
      final List<dynamic> decoded = jsonDecode(eventosJson);
      setState(() {
        _eventos = decoded.map((e) => EventoCompartido.fromJson(e)).toList();
      });

      for (final evento in _eventos) {
        _sincronizarCanalesMensajes(evento);
      }
    }
  }

  Future<void> _sincronizarCanalesMensajes(EventoCompartido evento) async {
    final userId = _prefs.getString('user_id') ?? '';
    if (userId.isEmpty) return;

    final userName = (_prefs.getString('profile_nombre') ?? '').trim();

    final memberIds = <String>{userId};
    for (final participante in evento.participantes) {
      if (participante.id.startsWith('user_')) {
        memberIds.add(participante.id);
      }
    }

    final eventRefId = evento.codigoCompartir;
    await _eventChatService.ensureChat(
      eventId: eventRefId,
      eventName: evento.nombre,
      memberIds: memberIds.toList(),
    );
    await _eventNotesService.ensureThread(
      eventId: eventRefId,
      eventName: evento.nombre,
      memberIds: memberIds.toList(),
    );

    // Referencia local para soporte de nombre si la app crea mensajes directos luego.
    if (userName.isNotEmpty) {
      await _prefs.setString('profile_nombre', userName);
    }
  }

  Future<void> _guardarEventos() async {
    final eventosJson = jsonEncode(_eventos.map((e) => e.toJson()).toList());
    await _prefs.setString('eventos_compartidos', eventosJson);
  }

  Future<void> _publicarEventoEnNube(EventoCompartido evento) async {
    await _firebaseEventsService.publishEvent(
      code: evento.codigoCompartir,
      eventData: evento.toJson(),
    );
  }

  Future<void> _eliminarEventoEnNube(String codigoEvento) async {
    await _firebaseEventsService.deleteEventByCode(codigoEvento);
  }

  String _generarCodigoCompartir() {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final random = Random();
    return String.fromCharCodes(
      Iterable.generate(6, (_) => chars.codeUnitAt(random.nextInt(chars.length))),
    );
  }

  void _crearNuevoEvento() {
    // Verificar límite de eventos para usuarios gratis
    if (!_isPremium && _eventos.length >= _maxEventosGratis) {
      _mostrarDialogoLimiteAlcanzado();
      return;
    }
    
    showDialog(
      context: context,
      builder: (context) => _DialogoNuevoEvento(
        onCrear: (evento) {
          setState(() {
            _eventos.add(evento);
          });
          _guardarEventos();
          _publicarEventoEnNube(evento);
          _sincronizarCanalesMensajes(evento);
        },
        generarCodigo: _generarCodigoCompartir,
        strings: widget.strings,
      ),
    );
  }
  
  void _mostrarDialogoLimiteAlcanzado() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.workspace_premium, color: Color(0xFFF59E0B), size: 28),
            const SizedBox(width: 12),
            Text(
              _tr(
                es: 'Límite alcanzado',
                en: 'Limit reached',
                pt: 'Limite atingido',
                it: 'Limite raggiunto',
                zh: '已达到限制',
                ja: '上限に達しました',
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _tr(
                es: 'Has llegado al límite de $_maxEventosGratis eventos compartidos gratuitos.',
                en: 'You reached the limit of $_maxEventosGratis free shared events.',
                pt: 'Você atingiu o limite de $_maxEventosGratis eventos compartilhados gratuitos.',
                it: 'Hai raggiunto il limite di $_maxEventosGratis eventi condivisi gratuiti.',
                zh: '你已达到 $_maxEventosGratis 个免费共享活动的上限。',
                ja: '無料の共有イベントは $_maxEventosGratis 件までです。',
              ),
              style: const TextStyle(fontSize: 16),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF7ED),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFF59E0B), width: 2),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _tr(
                      es: '✨ Con Premium obtén:',
                      en: '✨ With Premium you get:',
                      pt: '✨ Com Premium você tem:',
                      it: '✨ Con Premium ottieni:',
                      zh: '✨ 开通高级版可获得：',
                      ja: '✨ プレミアムで利用できる機能：',
                    ),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: Color(0xFFF59E0B),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Icon(Icons.check_circle, color: Color(0xFF22C55E), size: 20),
                      const SizedBox(width: 8),
                      Expanded(child: Text(widget.strings.eventosIlimitados)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Icon(Icons.check_circle, color: Color(0xFF22C55E), size: 20),
                      const SizedBox(width: 8),
                      Expanded(child: Text(_tr(es: 'Sin anuncios', en: 'No ads', pt: 'Sem anúncios', it: 'Senza annunci', zh: '无广告', ja: '広告なし'))),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Icon(Icons.check_circle, color: Color(0xFF22C55E), size: 20),
                      const SizedBox(width: 8),
                      Expanded(child: Text(_tr(es: 'Backup en la nube', en: 'Cloud backup', pt: 'Backup na nuvem', it: 'Backup cloud', zh: '云备份', ja: 'クラウドバックアップ'))),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Icon(Icons.check_circle, color: Color(0xFF22C55E), size: 20),
                      const SizedBox(width: 8),
                      Expanded(child: Text(_tr(es: 'Y mucho más...', en: 'And much more...', pt: 'E muito mais...', it: 'E molto altro...', zh: '还有更多...', ja: 'さらに多くの機能...'))),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFDCFCE7),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  const Icon(Icons.local_offer, color: Color(0xFF22C55E), size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _tr(
                        es: '🔥 50% de descuento por tiempo limitado',
                        en: '🔥 50% discount for a limited time',
                        pt: '🔥 50% de desconto por tempo limitado',
                        it: '🔥 50% di sconto per tempo limitato',
                        zh: '🔥 限时 5 折优惠',
                        ja: '🔥 期間限定50%オフ',
                      ),
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF22C55E),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              _tr(
                es: 'Tal vez después',
                en: 'Maybe later',
                pt: 'Talvez depois',
                it: 'Forse dopo',
                zh: '稍后再说',
                ja: '後で',
              ),
            ),
          ),
          ElevatedButton.icon(
            onPressed: () async {
              Navigator.pop(context);
              final result = await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => PremiumScreen(
                    strings: widget.strings,
                    source: 'eventos_limite',
                  ),
                ),
              );
              if (result == true) {
                await _checkPremiumStatus();
                if (_isPremium) {
                  _crearNuevoEvento();
                }
              }
            },
            icon: const Icon(Icons.workspace_premium),
            label: Text(widget.strings.premiumEstrella),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFF59E0B),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            ),
          ),
        ],
      ),
    );
  }

  void _verDetalleEvento(EventoCompartido evento) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DetalleEventoScreen(
          evento: evento,
          strings: widget.strings,
          currency: widget.currency,
          onActualizado: () {
            _guardarEventos();
            _publicarEventoEnNube(evento);
            setState(() {});
          },
        ),
      ),
    );
  }

  void _compartirEvento(EventoCompartido evento) {
    final payload = base64UrlEncode(utf8.encode(jsonEncode(evento.toJson())));
    final token = '$_eventTokenPrefix$payload';
    Clipboard.setData(ClipboardData(text: token));

    final texto = '''
🎉 ¡Únete a mi evento en Zentavo!

📋 ${evento.nombre}
💰 Presupuesto: ${widget.currency.formatAmount(evento.presupuesto)}
👥 Participantes: ${evento.participantes.length}

🔑 Código: ${evento.codigoCompartir}

📦 Token de unión (cópialo completo):
$token

Descarga Zentavo y únete usando este código.
''';

    Share.share(texto);
    
    // Mostrar diálogo con código
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.share, color: Color(0xFF0EA5A4)),
            const SizedBox(width: 8),
            Text(widget.strings.eventosCompartidos),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_tr(es: 'Comparte este código con tus amigos:', en: 'Share this code with your friends:', pt: 'Compartilhe este código com seus amigos:', it: 'Condividi questo codice con i tuoi amici:', zh: '把这个代码分享给你的朋友：', ja: 'このコードを友だちに共有してください：'), 
              style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF0EA5A4).withOpacity(0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF0EA5A4), width: 2),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    evento.codigoCompartir,
                    style: const TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 4,
                      color: Color(0xFF0EA5A4),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.copy),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: evento.codigoCompartir));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(_tr(es: 'Código copiado', en: 'Code copied', pt: 'Código copiado', it: 'Codice copiato', zh: '代码已复制', ja: 'コードをコピーしました'))),
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              _tr(
                es: 'El token completo ya quedó copiado al portapapeles.',
                en: 'The full token was copied to clipboard.',
                pt: 'O token completo já foi copiado para a área de transferência.',
                it: 'Il token completo è stato copiato negli appunti.',
                zh: '完整令牌已复制到剪贴板。',
                ja: '完全なトークンをクリップボードにコピーしました。',
              ),
              style: TextStyle(color: Colors.grey[700], fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: token));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(_tr(es: 'Token copiado', en: 'Token copied', pt: 'Token copiado', it: 'Token copiato', zh: '令牌已复制', ja: 'トークンをコピーしました'))),
              );
            },
            icon: const Icon(Icons.copy),
            label: Text(_tr(es: 'Copiar token', en: 'Copy token', pt: 'Copiar token', it: 'Copia token', zh: '复制令牌', ja: 'トークンをコピー')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(_tr(es: 'Cerrar', en: 'Close', pt: 'Fechar', it: 'Chiudi', zh: '关闭', ja: '閉じる')),
          ),
        ],
      ),
    );
  }

  Future<void> _importarEvento(EventoCompartido eventoImportado) async {
    final yaExiste = _eventos.any(
      (e) => e.id == eventoImportado.id || e.codigoCompartir == eventoImportado.codigoCompartir,
    );
    if (yaExiste) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_tr(es: 'Este evento ya está en tu lista', en: 'This event is already in your list', pt: 'Este evento já está na sua lista', it: 'Questo evento è già nella tua lista', zh: '此活动已在你的列表中', ja: 'このイベントはすでに追加済みです'))),
        );
      }
      return;
    }

    eventoImportado.id = 'evento_${DateTime.now().millisecondsSinceEpoch}';
    setState(() {
      _eventos.add(eventoImportado);
    });
    await _guardarEventos();
    await _sincronizarCanalesMensajes(eventoImportado);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_tr(es: '✅ Te uniste al evento: ${eventoImportado.nombre}', en: '✅ You joined: ${eventoImportado.nombre}', pt: '✅ Você entrou no evento: ${eventoImportado.nombre}', it: '✅ Ti sei unito all’evento: ${eventoImportado.nombre}', zh: '✅ 已加入活动: ${eventoImportado.nombre}', ja: '✅ イベントに参加しました: ${eventoImportado.nombre}'))),
      );
    }
  }

  void _unirseConCodigo() {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.group_add, color: Color(0xFF0EA5A4)),
            const SizedBox(width: 8),
            Text(_tr(es: 'Unirse a evento', en: 'Join event', pt: 'Entrar no evento', it: 'Partecipa all’evento', zh: '加入活动', ja: 'イベントに参加')),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_tr(es: 'Ingresa el código del evento compartido:', en: 'Enter the shared event code:', pt: 'Digite o código do evento compartilhado:', it: 'Inserisci il codice dell’evento condiviso:', zh: '输入共享活动代码：', ja: '共有イベントコードを入力してください：')),
            const SizedBox(height: 16),
            TextField(
              controller: controller,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                border: OutlineInputBorder(),
                labelText: _tr(es: 'Código o token', en: 'Code or token', pt: 'Código ou token', it: 'Codice o token', zh: '代码或令牌', ja: 'コードまたはトークン'),
                hintText: _tr(es: 'ABC123 o ZENTAVO_EVT:...', en: 'ABC123 or ZENTAVO_EVT:...', pt: 'ABC123 ou ZENTAVO_EVT:...', it: 'ABC123 o ZENTAVO_EVT:...', zh: 'ABC123 或 ZENTAVO_EVT:...', ja: 'ABC123 または ZENTAVO_EVT:...'),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(_tr(es: 'Cancelar', en: 'Cancel', pt: 'Cancelar', it: 'Annulla', zh: '取消', ja: 'キャンセル')),
          ),
          ElevatedButton(
            onPressed: () async {
              final raw = controller.text.trim();
              if (raw.isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(_tr(es: 'Ingresa un código o token', en: 'Enter a code or token', pt: 'Digite um código ou token', it: 'Inserisci un codice o token', zh: '请输入代码或令牌', ja: 'コードまたはトークンを入力してください'))),
                );
                return;
              }

              final input = raw.toUpperCase();

              if (input.startsWith(_eventTokenPrefix)) {
                try {
                  final payload = raw.substring(_eventTokenPrefix.length);
                  final jsonStr = utf8.decode(base64Url.decode(payload));
                  final Map<String, dynamic> data = jsonDecode(jsonStr);
                  final eventoImportado = EventoCompartido.fromJson(data);
                  Navigator.pop(context);
                  await _importarEvento(eventoImportado);
                } catch (_) {
                  Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(_tr(es: 'Token inválido. Pide que te compartan el texto completo del evento.', en: 'Invalid token. Ask for the full shared event text.', pt: 'Token inválido. Peça o texto completo do evento.', it: 'Token non valido. Chiedi il testo completo dell’evento.', zh: '令牌无效。请让对方分享完整文本。', ja: 'トークンが無効です。イベント全文を共有してもらってください。'))),
                  );
                }
                return;
              }

              final codigo = input;
              final existeLocal = _eventos.any((e) => e.codigoCompartir == codigo);
              if (existeLocal) {
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(_tr(es: 'Ese código corresponde a un evento local de este dispositivo.', en: 'That code matches a local event on this device.', pt: 'Esse código corresponde a um evento local deste dispositivo.', it: 'Quel codice corrisponde a un evento locale di questo dispositivo.', zh: '该代码对应本机本地活动。', ja: 'このコードはこの端末のローカルイベントです。')),
                  ),
                );
                return;
              }

              final remoteJson = await _firebaseEventsService.fetchEventByCode(codigo);
              if (remoteJson != null) {
                try {
                  final eventoImportado = EventoCompartido.fromJson(remoteJson);
                  Navigator.pop(context);
                  await _importarEvento(eventoImportado);
                  return;
                } catch (_) {
                  // Continúa con mensaje de fallback.
                }
              }

              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    _tr(es: 'Código no encontrado. Si no tienes Firebase activo, usa el token del evento (ZENTAVO_EVT:...).', en: 'Code not found. If Firebase is not active, use the event token (ZENTAVO_EVT:...).', pt: 'Código não encontrado. Se o Firebase não estiver ativo, use o token do evento (ZENTAVO_EVT:...).', it: 'Codice non trovato. Se Firebase non è attivo, usa il token evento (ZENTAVO_EVT:...).', zh: '未找到代码。如果 Firebase 未启用，请使用活动令牌 (ZENTAVO_EVT:...)。', ja: 'コードが見つかりません。Firebase が有効でない場合はイベントトークン (ZENTAVO_EVT:...) を使用してください。'),
                  ),
                ),
              );
            },
            child: Text(_tr(es: 'Unirse', en: 'Join', pt: 'Entrar', it: 'Partecipa', zh: '加入', ja: '参加')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          // Indicador de eventos usados (solo para usuarios gratis)
          if (!_isPremium)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: _eventos.length >= _maxEventosGratis 
                    ? const Color(0xFFFEF2F2) 
                    : const Color(0xFFF0FDF4),
                border: Border(
                  bottom: BorderSide(
                    color: _eventos.length >= _maxEventosGratis 
                        ? const Color(0xFFEF4444) 
                        : const Color(0xFF22C55E),
                    width: 2,
                  ),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    _eventos.length >= _maxEventosGratis 
                        ? Icons.warning_amber_rounded 
                        : Icons.event_available,
                    color: _eventos.length >= _maxEventosGratis 
                        ? const Color(0xFFEF4444) 
                        : const Color(0xFF22C55E),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _eventos.length >= _maxEventosGratis
                              ? _tr(es: 'Límite alcanzado', en: 'Limit reached', pt: 'Limite atingido', it: 'Limite raggiunto', zh: '已达到限制', ja: '上限に達しました')
                              : _tr(es: 'Eventos: ${_eventos.length}/$_maxEventosGratis (Gratis)', en: 'Events: ${_eventos.length}/$_maxEventosGratis (Free)', pt: 'Eventos: ${_eventos.length}/$_maxEventosGratis (Grátis)', it: 'Eventi: ${_eventos.length}/$_maxEventosGratis (Gratis)', zh: '活动：${_eventos.length}/$_maxEventosGratis（免费）', ja: 'イベント: ${_eventos.length}/$_maxEventosGratis（無料）'),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: _eventos.length >= _maxEventosGratis 
                                ? const Color(0xFFEF4444) 
                                : const Color(0xFF22C55E),
                          ),
                        ),
                        if (_eventos.length < _maxEventosGratis)
                          Text(
                            _tr(es: 'Puedes crear ${_maxEventosGratis - _eventos.length} más', en: 'You can create ${_maxEventosGratis - _eventos.length} more', pt: 'Você pode criar mais ${_maxEventosGratis - _eventos.length}', it: 'Puoi crearne altri ${_maxEventosGratis - _eventos.length}', zh: '你还可以创建 ${_maxEventosGratis - _eventos.length} 个', ja: 'あと ${_maxEventosGratis - _eventos.length} 件作成できます'),
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey[600],
                            ),
                          ),
                      ],
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () async {
                      final result = await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => PremiumScreen(
                            strings: widget.strings,
                            source: 'eventos_banner',
                          ),
                        ),
                      );
                      if (result == true) {
                        _checkPremiumStatus();
                      }
                    },
                    icon: const Icon(Icons.workspace_premium, size: 18),
                    label: Text(widget.strings.premiumEstrella),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFFF59E0B),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    ),
                  ),
                ],
              ),
            ),
          
          // Contenido principal
          Expanded(
            child: _eventos.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.event_available,
                          size: 80,
                          color: Theme.of(context).colorScheme.primary.withOpacity(0.3),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          _tr(es: 'No hay eventos compartidos', en: 'No shared events yet', pt: 'Não há eventos compartilhados', it: 'Nessun evento condiviso', zh: '暂无共享活动', ja: '共有イベントはありません'),
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _tr(es: 'Crea un evento para viajes, juntadas\no eventos especiales', en: 'Create an event for trips, hangouts\nor special occasions', pt: 'Crie um evento para viagens, encontros\nou ocasiões especiais', it: 'Crea un evento per viaggi, uscite\no occasioni speciali', zh: '为旅行、聚会\n或特别场景创建活动', ja: '旅行や集まり\n特別なイベント用に作成しましょう'),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.grey[600]),
                        ),
                        if (!_isPremium) ...[
                          const SizedBox(height: 16),
                          Container(
                            margin: const EdgeInsets.symmetric(horizontal: 40),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFF7ED),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: const Color(0xFFF59E0B), width: 1),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.info_outline, color: Color(0xFFF59E0B), size: 20),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _tr(es: 'Versión gratuita: hasta $_maxEventosGratis eventos', en: 'Free version: up to $_maxEventosGratis events', pt: 'Versão gratuita: até $_maxEventosGratis eventos', it: 'Versione gratuita: fino a $_maxEventosGratis eventi', zh: '免费版：最多 $_maxEventosGratis 个活动', ja: '無料版: 最大 $_maxEventosGratis 件'),
                                    style: const TextStyle(fontSize: 13),
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 24),
                        ElevatedButton.icon(
                          onPressed: _crearNuevoEvento,
                          icon: const Icon(Icons.add),
                          label: Text(_tr(es: 'Crear evento', en: 'Create event', pt: 'Criar evento', it: 'Crea evento', zh: '创建活动', ja: 'イベントを作成')),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0EA5A4),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                          ),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: _unirseConCodigo,
                          icon: const Icon(Icons.group_add),
                          label: Text(_tr(es: 'Unirse con código', en: 'Join with code', pt: 'Entrar com código', it: 'Partecipa con codice', zh: '使用代码加入', ja: 'コードで参加')),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: _eventos.length,
                    itemBuilder: (context, index) {
                      final evento = _eventos[index];
                      return _EventoCard(
                        evento: evento,
                        currency: widget.currency,
                        strings: widget.strings,
                        onTap: () => _verDetalleEvento(evento),
                        onCompartir: () => _compartirEvento(evento),
                        onEliminar: () {
                          final codigoEliminar = evento.codigoCompartir;
                          setState(() {
                            _eventos.removeAt(index);
                          });
                          _guardarEventos();
                          _eliminarEventoEnNube(codigoEliminar);
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          FloatingActionButton(
            heroTag: 'unirse',
            backgroundColor: Colors.white,
            foregroundColor: const Color(0xFF0EA5A4),
            onPressed: _unirseConCodigo,
            child: const Icon(Icons.group_add),
          ),
          const SizedBox(height: 12),
          FloatingActionButton.extended(
            heroTag: 'crear',
            backgroundColor: const Color(0xFF0EA5A4),
            onPressed: _crearNuevoEvento,
            icon: const Icon(Icons.add),
            label: Text(_tr(es: 'Crear evento', en: 'Create event', pt: 'Criar evento', it: 'Crea evento', zh: '创建活动', ja: 'イベント作成')),
          ),
        ],
      ),
    );
  }
}

/// Widget para mostrar una tarjeta de evento
class _EventoCard extends StatelessWidget {
  final EventoCompartido evento;
  final AppCurrency currency;
  final AppStrings strings;
  final VoidCallback onTap;
  final VoidCallback onCompartir;
  final VoidCallback onEliminar;

  const _EventoCard({
    Key? key,
    required this.evento,
    required this.currency,
    required this.strings,
    required this.onTap,
    required this.onCompartir,
    required this.onEliminar,
  }) : super(key: key);

  String _tr({
    required String es,
    String? en,
    String? pt,
    String? it,
    String? zh,
    String? ja,
  }) {
    switch (strings.language) {
      case AppLanguage.english:
        return en ?? es;
      case AppLanguage.portuguese:
        return pt ?? es;
      case AppLanguage.italian:
        return it ?? es;
      case AppLanguage.chinese:
        return zh ?? es;
      case AppLanguage.japanese:
        return ja ?? es;
      case AppLanguage.spanish:
        return es;
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = Color(int.parse('FF${evento.colorHex}', radix: 16));
    final porcentaje = evento.porcentajeGastado;
    final excedido = porcentaje > 100;

    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      elevation: 3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: color.withOpacity(0.1),
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(16),
                  topRight: Radius.circular(16),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.event, color: Colors.white, size: 28),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          evento.nombre,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (evento.descripcion.isNotEmpty)
                          Text(
                            evento.descripcion,
                            style: TextStyle(
                              color: Colors.grey[600],
                              fontSize: 14,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    onSelected: (value) {
                      if (value == 'compartir') {
                        onCompartir();
                      } else if (value == 'eliminar') {
                        onEliminar();
                      }
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(
                        value: 'compartir',
                        child: Row(
                          children: [
                            Icon(Icons.share, size: 20),
                            SizedBox(width: 8),
                            Text('Compartir'),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'eliminar',
                        child: Row(
                          children: [
                            Icon(Icons.delete, size: 20, color: Colors.red),
                            SizedBox(width: 8),
                            Text('Eliminar', style: TextStyle(color: Colors.red)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _tr(es: 'Presupuesto', en: 'Budget', pt: 'Orçamento', it: 'Budget', zh: '预算', ja: '予算'),
                            style: TextStyle(
                              color: Colors.grey[600],
                              fontSize: 12,
                            ),
                          ),
                          Text(
                            currency.formatAmount(evento.presupuesto),
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            _tr(es: 'Gastado', en: 'Spent', pt: 'Gasto', it: 'Speso', zh: '已花费', ja: '支出済み'),
                            style: TextStyle(
                              color: Colors.grey[600],
                              fontSize: 12,
                            ),
                          ),
                          Text(
                            currency.formatAmount(evento.totalGastado),
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: excedido ? Colors.red : null,
                            ),
                          ),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            _tr(es: 'Restante', en: 'Remaining', pt: 'Restante', it: 'Rimanente', zh: '剩余', ja: '残り'),
                            style: TextStyle(
                              color: Colors.grey[600],
                              fontSize: 12,
                            ),
                          ),
                          Text(
                            currency.formatAmount(evento.saldoRestante),
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: excedido ? Colors.red : const Color(0xFF22C55E),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: (porcentaje / 100).clamp(0, 1),
                      minHeight: 8,
                      backgroundColor: Colors.grey[200],
                      valueColor: AlwaysStoppedAnimation(
                        excedido ? Colors.red : color,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.people, size: 16, color: Colors.grey),
                          const SizedBox(width: 4),
                          Text(
                            '${evento.participantes.length} participantes',
                            style: TextStyle(color: Colors.grey[600], fontSize: 12),
                          ),
                        ],
                      ),
                      Text(
                        '${porcentaje.toStringAsFixed(1)}%',
                        style: TextStyle(
                          color: excedido ? Colors.red : Colors.grey[600],
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Diálogo para crear un nuevo evento
class _DialogoNuevoEvento extends StatefulWidget {
  final Function(EventoCompartido) onCrear;
  final String Function() generarCodigo;
  final AppStrings strings;

  const _DialogoNuevoEvento({
    Key? key,
    required this.onCrear,
    required this.generarCodigo,
    required this.strings,
  }) : super(key: key);

  @override
  State<_DialogoNuevoEvento> createState() => _DialogoNuevoEventoState();
}

class _DialogoNuevoEventoState extends State<_DialogoNuevoEvento> {
  final _nombreController = TextEditingController();
  final _descripcionController = TextEditingController();
  final _presupuestoController = TextEditingController();
  final _nombreParticipanteController = TextEditingController();
  DateTime _fechaInicio = DateTime.now();
  DateTime? _fechaFin;
  List<Participante> _participantes = [];
  String _colorSeleccionado = '6366F1';

  final List<String> _colores = [
    '6366F1', // Indigo
    'EC4899', // Pink
    'F59E0B', // Amber
    '10B981', // Emerald
    '8B5CF6', // Violet
    'EF4444', // Red
    '3B82F6', // Blue
    '14B8A6', // Teal
  ];

  String _tr({
    required String es,
    String? en,
    String? pt,
    String? it,
    String? zh,
    String? ja,
  }) {
    switch (widget.strings.language) {
      case AppLanguage.english:
        return en ?? es;
      case AppLanguage.portuguese:
        return pt ?? es;
      case AppLanguage.italian:
        return it ?? es;
      case AppLanguage.chinese:
        return zh ?? es;
      case AppLanguage.japanese:
        return ja ?? es;
      case AppLanguage.spanish:
        return es;
    }
  }

  @override
  void initState() {
    super.initState();
    // Agregar "Yo" como primer participante
    _participantes.add(Participante(
      id: 'yo_${DateTime.now().millisecondsSinceEpoch}',
      nombre: 'Yo',
      esYo: true,
    ));
  }

  void _agregarParticipante() {
    if (_nombreParticipanteController.text.trim().isEmpty) return;

    setState(() {
      _participantes.add(Participante(
        id: 'part_${DateTime.now().millisecondsSinceEpoch}',
        nombre: _nombreParticipanteController.text.trim(),
      ));
      _nombreParticipanteController.clear();
    });
  }

  void _crearEvento() {
    if (_nombreController.text.trim().isEmpty || _presupuestoController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_tr(es: 'Completa todos los campos requeridos', en: 'Complete all required fields', pt: 'Preencha todos os campos obrigatorios', it: 'Compila tutti i campi obbligatori', zh: '请填写所有必填项', ja: '必須項目をすべて入力してください'))),
      );
      return;
    }

    final evento = EventoCompartido(
      id: 'evento_${DateTime.now().millisecondsSinceEpoch}',
      nombre: _nombreController.text.trim(),
      descripcion: _descripcionController.text.trim(),
      presupuesto: double.tryParse(_presupuestoController.text) ?? 0,
      fechaInicio: _fechaInicio,
      fechaFin: _fechaFin,
      participantes: _participantes,
      gastos: [],
      colorHex: _colorSeleccionado,
      codigoCompartir: widget.generarCodigo(),
    );

    // Incrementar contador de eventos
    SharedPreferences.getInstance().then((prefs) {
      final eventosCreados = prefs.getInt('eventos_creados') ?? 0;
      prefs.setInt('eventos_creados', eventosCreados + 1);
    });

    widget.onCrear(evento);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      child: Container(
        constraints: const BoxConstraints(maxHeight: 600, maxWidth: 500),
        child: Column(
          children: [
            AppBar(
              title: Text(_tr(es: 'Nuevo evento', en: 'New event', pt: 'Novo evento', it: 'Nuovo evento', zh: '新建活动', ja: '新しいイベント')),
              automaticallyImplyLeading: false,
              actions: [
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  TextField(
                    controller: _nombreController,
                      decoration: InputDecoration(
                        labelText: _tr(es: 'Nombre del evento *', en: 'Event name *', pt: 'Nome do evento *', it: 'Nome evento *', zh: '活动名称 *', ja: 'イベント名 *'),
                        hintText: _tr(es: 'Ej: Viaje a la playa', en: 'Ex: Beach trip', pt: 'Ex: Viagem a praia', it: 'Es: Viaggio al mare', zh: '例如：海边旅行', ja: '例: 海への旅行'),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _descripcionController,
                      decoration: InputDecoration(
                        labelText: _tr(es: 'Descripción', en: 'Description', pt: 'Descricao', it: 'Descrizione', zh: '描述', ja: '説明'),
                        hintText: _tr(es: 'Opcional', en: 'Optional', pt: 'Opcional', it: 'Opzionale', zh: '可选', ja: '任意'),
                      border: OutlineInputBorder(),
                    ),
                    maxLines: 2,
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _presupuestoController,
                      decoration: InputDecoration(
                        labelText: _tr(es: 'Presupuesto *', en: 'Budget *', pt: 'Orcamento *', it: 'Budget *', zh: '预算 *', ja: '予算 *'),
                      hintText: '0.00',
                      border: OutlineInputBorder(),
                        prefixIcon: const Icon(Icons.attach_money),
                    ),
                    keyboardType: TextInputType.number,
                  ),
                  const SizedBox(height: 16),
                    Text(_tr(es: 'Color del evento:', en: 'Event color:', pt: 'Cor do evento:', it: 'Colore evento:', zh: '活动颜色：', ja: 'イベントカラー:'), style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: _colores.map((color) {
                      final isSelected = color == _colorSeleccionado;
                      return GestureDetector(
                        onTap: () => setState(() => _colorSeleccionado = color),
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: Color(int.parse('FF$color', radix: 16)),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: isSelected ? Colors.black : Colors.transparent,
                              width: 3,
                            ),
                          ),
                          child: isSelected
                              ? const Icon(Icons.check, color: Colors.white, size: 20)
                              : null,
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 16),
                    Text(_tr(es: 'Participantes:', en: 'Participants:', pt: 'Participantes:', it: 'Partecipanti:', zh: '参与者：', ja: '参加者:'), style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  ..._participantes.map((p) => Chip(
                        label: Text(p.nombre),
                        deleteIcon: p.esYo ? null : const Icon(Icons.close, size: 18),
                        onDeleted: p.esYo
                            ? null
                            : () => setState(() => _participantes.remove(p)),
                      )),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _nombreParticipanteController,
                            decoration: InputDecoration(
                              hintText: _tr(es: 'Nombre del participante', en: 'Participant name', pt: 'Nome do participante', it: 'Nome partecipante', zh: '参与者姓名', ja: '参加者名'),
                            border: OutlineInputBorder(),
                          ),
                          onSubmitted: (_) => _agregarParticipante(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        onPressed: _agregarParticipante,
                        icon: const Icon(Icons.add_circle),
                        color: const Color(0xFF0EA5A4),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _crearEvento,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0EA5A4),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                  child: Text(_tr(es: 'Crear evento', en: 'Create event', pt: 'Criar evento', it: 'Crea evento', zh: '创建活动', ja: 'イベント作成'), style: const TextStyle(fontSize: 16)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pantalla de detalle de un evento compartido
class DetalleEventoScreen extends StatefulWidget {
  final EventoCompartido evento;
  final AppStrings strings;
  final AppCurrency currency;
  final VoidCallback onActualizado;

  const DetalleEventoScreen({
    Key? key,
    required this.evento,
    required this.strings,
    required this.currency,
    required this.onActualizado,
  }) : super(key: key);

  @override
  State<DetalleEventoScreen> createState() => _DetalleEventoScreenState();
}

class _DetalleEventoScreenState extends State<DetalleEventoScreen> {
  final TextEditingController _nombreParticipanteController = TextEditingController();

  String _tr({
    required String es,
    String? en,
    String? pt,
    String? it,
    String? zh,
    String? ja,
  }) {
    switch (widget.strings.language) {
      case AppLanguage.english:
        return en ?? es;
      case AppLanguage.portuguese:
        return pt ?? es;
      case AppLanguage.italian:
        return it ?? es;
      case AppLanguage.chinese:
        return zh ?? es;
      case AppLanguage.japanese:
        return ja ?? es;
      case AppLanguage.spanish:
        return es;
    }
  }

  @override
  void dispose() {
    _nombreParticipanteController.dispose();
    super.dispose();
  }

  void _agregarGasto() {
    showDialog(
      context: context,
      builder: (context) => _DialogoNuevoGasto(
        evento: widget.evento,
        strings: widget.strings,
        onAgregar: (gasto) {
          setState(() {
            widget.evento.gastos.add(gasto);
          });
          widget.onActualizado();
        },
      ),
    );
  }

  void _adjuntarPersona() {
    showDialog(
      context: context,
        builder: (context) => AlertDialog(
          title: Row(
          children: [
            Icon(Icons.person_add, color: Color(0xFF0EA5A4)),
            SizedBox(width: 8),
            Text(_tr(es: 'Adjuntar persona', en: 'Add person', pt: 'Adicionar pessoa', it: 'Aggiungi persona', zh: '添加人员', ja: 'メンバー追加')),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Agrega a alguien que participará en este evento',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _nombreParticipanteController,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Nombre de la persona',
                hintText: 'Ej: María, Juan, etc.',
                prefixIcon: Icon(Icons.person),
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => _confirmarAgregarParticipante(),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              _nombreParticipanteController.clear();
              Navigator.pop(context);
            },
            child: Text(_tr(es: 'Cancelar', en: 'Cancel', pt: 'Cancelar', it: 'Annulla', zh: '取消', ja: 'キャンセル')),
          ),
          ElevatedButton.icon(
            onPressed: _confirmarAgregarParticipante,
            icon: const Icon(Icons.person_add),
            label: Text(_tr(es: 'Agregar', en: 'Add', pt: 'Adicionar', it: 'Aggiungi', zh: '添加', ja: '追加')),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0EA5A4),
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  void _confirmarAgregarParticipante() {
    if (_nombreParticipanteController.text.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
          content: Text(_tr(es: 'Por favor ingresa un nombre', en: 'Please enter a name', pt: 'Por favor, digite um nome', it: 'Inserisci un nome', zh: '请输入姓名', ja: '名前を入力してください')),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    // Verificar que no exista ya un participante con ese nombre
    final nombreNuevo = _nombreParticipanteController.text.trim();
    final yaExiste = widget.evento.participantes.any(
      (p) => p.nombre.toLowerCase() == nombreNuevo.toLowerCase(),
    );

    if (yaExiste) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
          content: Text(_tr(es: 'Ya existe un participante con ese nombre', en: 'A participant with that name already exists', pt: 'Já existe um participante com esse nome', it: 'Esiste già un partecipante con questo nome', zh: '已存在同名参与者', ja: '同じ名前の参加者がすでにいます')),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    setState(() {
      widget.evento.participantes.add(Participante(
        id: 'part_${DateTime.now().millisecondsSinceEpoch}',
        nombre: nombreNuevo,
      ));
    });
    widget.onActualizado();
    
    _nombreParticipanteController.clear();
    Navigator.pop(context);
    
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(_tr(es: '$nombreNuevo se agrego al evento', en: '$nombreNuevo was added to the event', pt: '$nombreNuevo foi adicionado ao evento', it: '$nombreNuevo è stato aggiunto all’evento', zh: '$nombreNuevo 已添加到活动', ja: '$nombreNuevo をイベントに追加しました')),
        backgroundColor: Colors.green,
        action: SnackBarAction(
          label: 'OK',
          textColor: Colors.white,
          onPressed: () {},
        ),
      ),
    );
  }

  Map<String, double> _calcularGastosPorParticipante() {
    final Map<String, double> gastos = {};
    for (var participante in widget.evento.participantes) {
      gastos[participante.id] = 0;
    }
    for (var gasto in widget.evento.gastos) {
      gastos[gasto.participanteId] = (gastos[gasto.participanteId] ?? 0) + gasto.monto;
    }
    return gastos;
  }

  /// Calcula el balance de cada participante (lo que pagó - lo que debe pagar)
  Map<String, double> _calcularBalances() {
    final gastosPorParticipante = _calcularGastosPorParticipante();
    final totalGastado = widget.evento.totalGastado;
    final numParticipantes = widget.evento.participantes.length;
    
    if (numParticipantes == 0 || totalGastado == 0) {
      return {};
    }
    
    final montoPorPersona = totalGastado / numParticipantes;
    final Map<String, double> balances = {};
    
    for (var participante in widget.evento.participantes) {
      final gastado = gastosPorParticipante[participante.id] ?? 0;
      balances[participante.id] = gastado - montoPorPersona;
    }
    
    return balances;
  }

  /// Calcula las deudas optimizadas entre participantes
  List<Map<String, dynamic>> _calcularDeudas() {
    final balances = _calcularBalances();
    if (balances.isEmpty) return [];
    
    // Separar deudores y acreedores
    final deudores = <String, double>{};
    final acreedores = <String, double>{};
    
    balances.forEach((id, balance) {
      if (balance < -0.01) {
        deudores[id] = -balance; // Debe pagar
      } else if (balance > 0.01) {
        acreedores[id] = balance; // Debe recibir
      }
    });
    
    // Crear lista de transacciones
    final transacciones = <Map<String, dynamic>>[];
    
    final listaDeudores = deudores.entries.toList();
    final listaAcreedores = acreedores.entries.toList();
    
    int i = 0, j = 0;
    while (i < listaDeudores.length && j < listaAcreedores.length) {
      final deudor = listaDeudores[i];
      final acreedor = listaAcreedores[j];
      
      final monto = min(deudor.value, acreedor.value);
      
      transacciones.add({
        'deudorId': deudor.key,
        'acreedorId': acreedor.key,
        'monto': monto,
      });
      
      listaDeudores[i] = MapEntry(deudor.key, deudor.value - monto);
      listaAcreedores[j] = MapEntry(acreedor.key, acreedor.value - monto);
      
      if (listaDeudores[i].value < 0.01) i++;
      if (listaAcreedores[j].value < 0.01) j++;
    }
    
    return transacciones;
  }

  /// Verifica si el usuario tiene Premium
  Future<bool> _verificarPremium() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('is_premium') ?? false;
  }

  /// Muestra diálogo de upgrade a Premium
  void _mostrarDialogoPremium(String feature) {
    showDialog(
      context: context,
        builder: (context) => AlertDialog(
          title: Row(
          children: [
            Icon(Icons.workspace_premium, color: Color(0xFFF59E0B)),
            SizedBox(width: 12),
            Text(_tr(es: 'Funcion Premium', en: 'Premium feature', pt: 'Funcionalidade Premium', it: 'Funzione Premium', zh: '高级功能', ja: 'プレミアム機能')),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_tr(es: '$feature es una funcion exclusiva para usuarios Premium.', en: '$feature is an exclusive Premium feature.', pt: '$feature e um recurso exclusivo Premium.', it: '$feature e una funzione esclusiva Premium.', zh: '$feature 是高级版专属功能。', ja: '$feature はプレミアム限定機能です。')),
            const SizedBox(height: 16),
            const Text(
              'Con Premium obtienes:',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(_tr(es: '✓ Solicitudes de pago personalizadas', en: '✓ Custom payment requests', pt: '✓ Solicitacoes de pagamento personalizadas', it: '✓ Richieste di pagamento personalizzate', zh: '✓ 自定义收款请求', ja: '✓ カスタム支払いリクエスト')),
            Text(_tr(es: '✓ Codigos QR para pagos rapidos', en: '✓ QR codes for fast payments', pt: '✓ Codigos QR para pagamentos rapidos', it: '✓ Codici QR per pagamenti rapidi', zh: '✓ 快速支付二维码', ja: '✓ 迅速な支払い用QRコード')),
            Text(_tr(es: '✓ Deep links a apps de pago', en: '✓ Deep links to payment apps', pt: '✓ Deep links para apps de pagamento', it: '✓ Deep link alle app di pagamento', zh: '✓ 支付应用深度链接', ja: '✓ 支払いアプリへのディープリンク')),
            Text(_tr(es: '✓ Eventos compartidos ilimitados', en: '✓ Unlimited shared events', pt: '✓ Eventos compartilhados ilimitados', it: '✓ Eventi condivisi illimitati', zh: '✓ 无限共享活动', ja: '✓ 無制限の共有イベント')),
            Text(_tr(es: '✓ Categorias personalizadas', en: '✓ Custom categories', pt: '✓ Categorias personalizadas', it: '✓ Categorie personalizzate', zh: '✓ 自定义类别', ja: '✓ カスタムカテゴリ')),
            Text(_tr(es: '✓ Sin anuncios', en: '✓ No ads', pt: '✓ Sem anuncios', it: '✓ Senza annunci', zh: '✓ 无广告', ja: '✓ 広告なし')),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(_tr(es: 'Ahora no', en: 'Not now', pt: 'Agora nao', it: 'Non ora', zh: '暂不', ja: '今はしない')),
          ),
          ElevatedButton.icon(
            onPressed: () {
              Navigator.pop(context);
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => PremiumScreen(strings: widget.strings)),
              );
            },
            icon: const Icon(Icons.star),
            label: Text(widget.strings.premiumEstrella),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFF59E0B),
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  /// Genera y comparte solicitud de pago vía WhatsApp/mensaje
  Future<void> _solicitarPago(String receptor, String pagador, double monto) async {
    final isPremium = await _verificarPremium();
    if (!isPremium) {
      _mostrarDialogoPremium('Solicitudes de pago');
      return;
    }

    final cbu = ''; // Se puede pedir al usuario
    final alias = '';
    final email = '';
    final telefono = '';

    final mensaje = PaymentRequestService.generarMensajeSolicitud(
      nombreReceptor: receptor,
      nombrePagador: pagador,
      monto: monto,
      simboloMoneda: widget.currency.symbol,
      concepto: widget.evento.nombre,
      cbu: cbu.isNotEmpty ? cbu : null,
      alias: alias.isNotEmpty ? alias : null,
      email: email.isNotEmpty ? email : null,
      telefono: telefono.isNotEmpty ? telefono : null,
    );

    await Share.share(
      mensaje,
      subject: 'Solicitud de pago - ${widget.evento.nombre}',
    );
  }

  /// Muestra QR de pago
  Future<void> _mostrarQRPago(String receptor, double monto) async {
    final isPremium = await _verificarPremium();
    if (!isPremium) {
      _mostrarDialogoPremium('Códigos QR de pago');
      return;
    }

    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final primaryColor = Theme.of(context).colorScheme.primary;

    showDialog(
      context: context,
      builder: (context) => PaymentQRWidget(
        receptor: receptor,
        monto: monto,
        moneda: widget.currency.symbol,
        concepto: widget.evento.nombre,
        cbu: null, // Se puede pedir al usuario
        email: null, // Se puede pedir al usuario
        isDarkMode: isDarkMode,
        primaryColor: primaryColor,
      ),
    );
  }

  /// Muestra opciones de pago con deep links
  Future<void> _mostrarOpcionesPago(String receptor, String pagador, double monto) async {
    final isPremium = await _verificarPremium();
    if (!isPremium) {
      _mostrarDialogoPremium('Deep links de pago');
      return;
    }

    showDialog(
      context: context,
        builder: (context) => AlertDialog(
          title: Row(
          children: [
            Icon(Icons.payment, color: Color(0xFF0EA5A4)),
            SizedBox(width: 12),
            Text(_tr(es: 'Opciones de pago', en: 'Payment options', pt: 'Opcoes de pagamento', it: 'Opzioni di pagamento', zh: '支付选项', ja: '支払いオプション')),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$pagador debe pagar ${widget.currency.formatAmount(monto)} a $receptor',
              style: const TextStyle(fontWeight: FontWeight.w600),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Por: ${widget.evento.nombre}',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const Divider(height: 24),
            const Text(
              'Selecciona cómo deseas pagar:',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 16),
            _BotonAppPago(
              app: PaymentApp.mercadoPago,
              onTap: () {
                // Abrir Mercado Pago
                Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                    content: Text(_tr(es: 'Abriendo Mercado Pago...', en: 'Opening Mercado Pago...', pt: 'Abrindo Mercado Pago...', it: 'Apertura Mercado Pago...', zh: '正在打开 Mercado Pago...', ja: 'Mercado Pago を開いています...')),
                    duration: Duration(seconds: 1),
                  ),
                );
              },
            ),
            const SizedBox(height: 8),
            _BotonAppPago(
              app: PaymentApp.paypal,
              onTap: () {
                Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                    content: Text(_tr(es: 'Abriendo PayPal...', en: 'Opening PayPal...', pt: 'Abrindo PayPal...', it: 'Apertura PayPal...', zh: '正在打开 PayPal...', ja: 'PayPal を開いています...')),
                    duration: Duration(seconds: 1),
                  ),
                );
              },
            ),
            const SizedBox(height: 8),
            _BotonAppPago(
              app: PaymentApp.venmo,
              onTap: () {
                Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                    content: Text(_tr(es: 'Abriendo Venmo...', en: 'Opening Venmo...', pt: 'Abrindo Venmo...', it: 'Apertura Venmo...', zh: '正在打开 Venmo...', ja: 'Venmo を開いています...')),
                    duration: Duration(seconds: 1),
                  ),
                );
              },
            ),
            const SizedBox(height: 8),
            _BotonAppPago(
              app: PaymentApp.transferencia,
              onTap: () {
                Navigator.pop(context);
                _solicitarPago(receptor, pagador, monto);
              },
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(_tr(es: 'Cancelar', en: 'Cancel', pt: 'Cancelar', it: 'Annulla', zh: '取消', ja: 'キャンセル')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final color = Color(int.parse('FF${widget.evento.colorHex}', radix: 16));
    final gastosPorParticipante = _calcularGastosPorParticipante();

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.evento.nombre),
        backgroundColor: color,
        actions: [
          IconButton(
            icon: const Icon(Icons.person_add),
            tooltip: 'Adjuntar persona',
            onPressed: _adjuntarPersona,
          ),
          IconButton(
            icon: const Icon(Icons.share),
            tooltip: 'Compartir evento',
            onPressed: () {
              final texto = '''
🎉 ${widget.evento.nombre}
💰 Presupuesto: ${widget.currency.formatAmount(widget.evento.presupuesto)}
💸 Gastado: ${widget.currency.formatAmount(widget.evento.totalGastado)}
🔑 Código: ${widget.evento.codigoCompartir}
''';
              Share.share(texto);
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Resumen del presupuesto
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _InfoChip(
                        label: _tr(es: 'Presupuesto', en: 'Budget', pt: 'Orçamento', it: 'Budget', zh: '预算', ja: '予算'),
                        valor: widget.currency.formatAmount(widget.evento.presupuesto),
                        icono: Icons.account_balance_wallet,
                        color: Colors.blue,
                      ),
                      _InfoChip(
                        label: _tr(es: 'Gastado', en: 'Spent', pt: 'Gasto', it: 'Speso', zh: '已花费', ja: '支出済み'),
                        valor: widget.currency.formatAmount(widget.evento.totalGastado),
                        icono: Icons.shopping_cart,
                        color: widget.evento.porcentajeGastado > 100 ? Colors.red : Colors.orange,
                      ),
                      _InfoChip(
                        label: _tr(es: 'Restante', en: 'Remaining', pt: 'Restante', it: 'Rimanente', zh: '剩余', ja: '残り'),
                        valor: widget.currency.formatAmount(widget.evento.saldoRestante),
                        icono: Icons.savings,
                        color: widget.evento.porcentajeGastado > 100 ? Colors.red : Colors.green,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: (widget.evento.porcentajeGastado / 100).clamp(0, 1),
                      minHeight: 12,
                      backgroundColor: Colors.grey[200],
                      valueColor: AlwaysStoppedAnimation(
                        widget.evento.porcentajeGastado > 100 ? Colors.red : color,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${widget.evento.porcentajeGastado.toStringAsFixed(1)}% ${_tr(es: 'del presupuesto', en: 'of budget', pt: 'do orçamento', it: 'del budget', zh: '预算已使用', ja: '予算に対して')}',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: widget.evento.porcentajeGastado > 100 ? Colors.red : null,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          // Gastos por participante
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.people, color: Color(0xFF0EA5A4)),
                          const SizedBox(width: 8),
                          Text(
                            _tr(es: 'Gastos por Participante', en: 'Expenses by Participant', pt: 'Gastos por Participante', it: 'Spese per partecipante', zh: '按参与者支出', ja: '参加者ごとの支出'),
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                      Text(
                        _tr(es: 'Mantén presionado para eliminar', en: 'Long press to remove', pt: 'Pressione e segure para remover', it: 'Tieni premuto per rimuovere', zh: '长按以删除', ja: '長押しで削除'),
                        style: TextStyle(
                          fontSize: 10,
                          color: Colors.grey[600],
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ],
                  ),
                  const Divider(),
                  ...widget.evento.participantes.map((participante) {
                    final gastoTotal = gastosPorParticipante[participante.id] ?? 0;
                    final tieneGastos = widget.evento.gastos.any((g) => g.participanteId == participante.id);
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        backgroundColor: color.withOpacity(0.2),
                        child: Text(
                          participante.nombre[0].toUpperCase(),
                          style: TextStyle(color: color, fontWeight: FontWeight.bold),
                        ),
                      ),
                      title: Row(
                        children: [
                          Text(participante.nombre),
                          if (participante.esYo)
                            Container(
                              margin: const EdgeInsets.only(left: 8),
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: color.withOpacity(0.2),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                'Tú',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: color,
                                ),
                              ),
                            ),
                        ],
                      ),
                      trailing: Text(
                        widget.currency.formatAmount(gastoTotal),
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      onLongPress: () {
                        if (tieneGastos) {
                          ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                              content: Text(_tr(es: 'No se puede eliminar a un participante con gastos registrados', en: 'You cannot remove a participant with registered expenses', pt: 'Nao e possivel remover um participante com gastos registrados', it: 'Non puoi rimuovere un partecipante con spese registrate', zh: '无法删除已有支出的参与者', ja: '支出が登録されている参加者は削除できません')),
                              backgroundColor: Colors.orange,
                            ),
                          );
                          return;
                        }
                        if (widget.evento.participantes.length <= 1) {
                          ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                              content: Text(_tr(es: 'Debe haber al menos un participante', en: 'There must be at least one participant', pt: 'Deve haver pelo menos um participante', it: 'Deve esserci almeno un partecipante', zh: '至少需要一名参与者', ja: '参加者は1人以上必要です')),
                              backgroundColor: Colors.orange,
                            ),
                          );
                          return;
                        }
                        showDialog(
                          context: context,
                          builder: (context) => AlertDialog(
                            title: Text(_tr(es: 'Eliminar participante', en: 'Remove participant', pt: 'Remover participante', it: 'Rimuovi partecipante', zh: '删除参与者', ja: '参加者を削除')),
                            content: Text(_tr(es: 'Deseas eliminar a ${participante.nombre} del evento?', en: 'Do you want to remove ${participante.nombre} from the event?', pt: 'Deseja remover ${participante.nombre} do evento?', it: 'Vuoi rimuovere ${participante.nombre} dall evento?', zh: '是否将 ${participante.nombre} 从活动中删除？', ja: '${participante.nombre} をイベントから削除しますか？')),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(context),
                                child: Text(_tr(es: 'Cancelar', en: 'Cancel', pt: 'Cancelar', it: 'Annulla', zh: '取消', ja: 'キャンセル')),
                              ),
                              TextButton(
                                onPressed: () {
                                  setState(() {
                                    widget.evento.participantes.remove(participante);
                                  });
                                  widget.onActualizado();
                                  Navigator.pop(context);
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(_tr(es: '${participante.nombre} eliminado del evento', en: '${participante.nombre} removed from the event', pt: '${participante.nombre} removido do evento', it: '${participante.nombre} rimosso dall evento', zh: '${participante.nombre} 已从活动中移除', ja: '${participante.nombre} をイベントから削除しました')),
                                      backgroundColor: Colors.green,
                                    ),
                                  );
                                },
                                child: Text(_tr(es: 'Eliminar', en: 'Remove', pt: 'Remover', it: 'Rimuovi', zh: '删除', ja: '削除'), style: const TextStyle(color: Colors.red)),
                              ),
                            ],
                          ),
                        );
                      },
                    );
                  }),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          // Balance y deudas (PREMIUM)
          if (widget.evento.totalGastado > 0 && widget.evento.participantes.length > 1)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.payments, color: Color(0xFF0EA5A4)),
                        const SizedBox(width: 8),
                        const Text(
                          'Balance de Pagos',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF59E0B).withOpacity(0.1),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFF59E0B), width: 1),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.workspace_premium, size: 14, color: Color(0xFFF59E0B)),
                              SizedBox(width: 4),
                              Text(
                                'Premium',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFFF59E0B),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Resumen simplificado de quién debe pagar a quién',
                      style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                    ),
                    const Divider(),
                    ..._calcularDeudas().map((deuda) {
                      final deudor = widget.evento.participantes
                          .firstWhere((p) => p.id == deuda['deudorId']);
                      final acreedor = widget.evento.participantes
                          .firstWhere((p) => p.id == deuda['acreedorId']);
                      final monto = deuda['monto'] as double;
                      
                      return Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF7ED),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFFBBF24), width: 1),
                        ),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Row(
                                    children: [
                                      CircleAvatar(
                                        radius: 16,
                                        backgroundColor: color.withOpacity(0.2),
                                        child: Text(
                                          deudor.nombre[0].toUpperCase(),
                                          style: TextStyle(
                                            color: color,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 14,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              deudor.nombre,
                                              style: const TextStyle(fontWeight: FontWeight.w600),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            const Text(
                                              'debe pagar',
                                              style: TextStyle(fontSize: 11, color: Colors.grey),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: const Color(0xFFFBBF24), width: 1),
                                  ),
                                  child: Text(
                                    widget.currency.formatAmount(monto),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                      color: Color(0xFFD97706),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Row(
                                    children: [
                                      const Icon(Icons.arrow_forward, size: 16, color: Color(0xFFD97706)),
                                      const SizedBox(width: 8),
                                      CircleAvatar(
                                        radius: 16,
                                        backgroundColor: Colors.green.withOpacity(0.2),
                                        child: Text(
                                          acreedor.nombre[0].toUpperCase(),
                                          style: const TextStyle(
                                            color: Colors.green,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 14,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          acreedor.nombre,
                                          style: const TextStyle(fontWeight: FontWeight.w600),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: () => _solicitarPago(acreedor.nombre, deudor.nombre, monto),
                                    icon: const Icon(Icons.message, size: 16),
                                    label: Text(_tr(es: 'Solicitar', en: 'Request', pt: 'Solicitar', it: 'Richiedi', zh: '请求', ja: '請求'), style: const TextStyle(fontSize: 12)),
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(vertical: 8),
                                      side: const BorderSide(color: Color(0xFF0EA5A4)),
                                      foregroundColor: const Color(0xFF0EA5A4),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: () => _mostrarQRPago(acreedor.nombre, monto),
                                    icon: const Icon(Icons.qr_code_2, size: 16),
                                    label: Text(_tr(es: 'QR', en: 'QR', pt: 'QR', it: 'QR', zh: '二维码', ja: 'QR'), style: const TextStyle(fontSize: 12)),
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(vertical: 8),
                                      side: const BorderSide(color: Color(0xFFF59E0B)),
                                      foregroundColor: const Color(0xFFF59E0B),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: () => _mostrarOpcionesPago(acreedor.nombre, deudor.nombre, monto),
                                    icon: const Icon(Icons.credit_card, size: 16),
                                    label: Text(_tr(es: 'Pagar', en: 'Pay', pt: 'Pagar', it: 'Paga', zh: '支付', ja: '支払う'), style: const TextStyle(fontSize: 12)),
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(vertical: 8),
                                      side: const BorderSide(color: Colors.green),
                                      foregroundColor: Colors.green,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    }),
                    if (_calcularDeudas().isEmpty)
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.green.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Row(
                          children: [
                            Icon(Icons.check_circle, color: Colors.green),
                            SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                '¡Todos están a mano! No hay deudas pendientes.',
                                style: TextStyle(color: Colors.green, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 16),
          // Lista de gastos
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _tr(es: 'Gastos Registrados', en: 'Registered Expenses', pt: 'Gastos Registrados', it: 'Spese registrate', zh: '已登记支出', ja: '登録済み支出'),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              Text(
                '${widget.evento.gastos.length}',
                style: const TextStyle(fontSize: 16, color: Colors.grey),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (widget.evento.gastos.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  children: [
                    Icon(Icons.receipt_long, size: 64, color: Colors.grey[300]),
                    const SizedBox(height: 8),
                    Text(
                      _tr(es: 'No hay gastos registrados', en: 'No expenses recorded', pt: 'Não há gastos registrados', it: 'Nessuna spesa registrata', zh: '暂无支出记录', ja: '支出の記録はありません'),
                      style: TextStyle(color: Colors.grey[600]),
                    ),
                  ],
                ),
              ),
            )
          else
            ...widget.evento.gastos.reversed.map((gasto) {
              final participante = widget.evento.participantes
                  .firstWhere((p) => p.id == gasto.participanteId);
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: color.withOpacity(0.2),
                    child: Text(
                      participante.nombre[0].toUpperCase(),
                      style: TextStyle(color: color, fontWeight: FontWeight.bold),
                    ),
                  ),
                  title: Text(gasto.titulo, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    '${participante.nombre} • ${gasto.categoria}\n${_formatearFecha(gasto.fecha)}',
                  ),
                  trailing: Text(
                    widget.currency.formatAmount(gasto.monto),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  isThreeLine: true,
                  onLongPress: () {
                    showDialog(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: Text(_tr(es: 'Eliminar gasto', en: 'Delete expense', pt: 'Excluir gasto', it: 'Elimina spesa', zh: '删除支出', ja: '支出を削除')),
                        content: Text(_tr(es: 'Estas seguro de eliminar este gasto?', en: 'Are you sure you want to delete this expense?', pt: 'Tem certeza que deseja excluir este gasto?', it: 'Sei sicuro di voler eliminare questa spesa?', zh: '确定要删除这条支出吗？', ja: 'この支出を削除してもよろしいですか？')),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: Text(_tr(es: 'Cancelar', en: 'Cancel', pt: 'Cancelar', it: 'Annulla', zh: '取消', ja: 'キャンセル')),
                          ),
                          TextButton(
                            onPressed: () {
                              setState(() {
                                widget.evento.gastos.remove(gasto);
                              });
                              widget.onActualizado();
                              Navigator.pop(context);
                            },
                            child: Text(_tr(es: 'Eliminar', en: 'Delete', pt: 'Excluir', it: 'Elimina', zh: '删除', ja: '削除'), style: const TextStyle(color: Colors.red)),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              );
            }),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _agregarGasto,
        backgroundColor: color,
        icon: const Icon(Icons.add),
        label: Text(_tr(es: 'Agregar gasto', en: 'Add expense', pt: 'Adicionar gasto', it: 'Aggiungi spesa', zh: '添加支出', ja: '支出を追加')),
      ),
    );
  }

  String _formatearFecha(DateTime fecha) {
    return '${fecha.day}/${fecha.month}/${fecha.year}';
  }
}

/// Widget para mostrar información en chips
class _InfoChip extends StatelessWidget {
  final String label;
  final String valor;
  final IconData icono;
  final Color color;

  const _InfoChip({
    Key? key,
    required this.label,
    required this.valor,
    required this.icono,
    required this.color,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Icon(icono, color: color, size: 24),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(color: Colors.grey[600], fontSize: 12),
        ),
        const SizedBox(height: 2),
        Text(
          valor,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
        ),
      ],
    );
  }
}

/// Diálogo para agregar un nuevo gasto
class _DialogoNuevoGasto extends StatefulWidget {
  final EventoCompartido evento;
  final AppStrings strings;
  final Function(GastoCompartido) onAgregar;

  const _DialogoNuevoGasto({
    Key? key,
    required this.evento,
    required this.strings,
    required this.onAgregar,
  }) : super(key: key);

  @override
  State<_DialogoNuevoGasto> createState() => _DialogoNuevoGastoState();
}

class _DialogoNuevoGastoState extends State<_DialogoNuevoGasto> {
  final _tituloController = TextEditingController();
  final _montoController = TextEditingController();
  final _notasController = TextEditingController();
  late String _participanteSeleccionado;
  late String _categoriaSeleccionada;

  final List<String> _categorias = [
    'Comida',
    'Transporte',
    'Hospedaje',
    'Diversión',
    'Compras',
    'Otro',
  ];

  String _tr({
    required String es,
    String? en,
    String? pt,
    String? it,
    String? zh,
    String? ja,
  }) {
    switch (widget.strings.language) {
      case AppLanguage.english:
        return en ?? es;
      case AppLanguage.portuguese:
        return pt ?? es;
      case AppLanguage.italian:
        return it ?? es;
      case AppLanguage.chinese:
        return zh ?? es;
      case AppLanguage.japanese:
        return ja ?? es;
      case AppLanguage.spanish:
        return es;
    }
  }

  @override
  void initState() {
    super.initState();
    _participanteSeleccionado = widget.evento.participantes.first.id;
    _categoriaSeleccionada = _categorias.first;
  }

  void _agregarGasto() {
    if (_tituloController.text.trim().isEmpty || _montoController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_tr(es: 'Completa todos los campos requeridos', en: 'Complete all required fields', pt: 'Preencha todos os campos obrigatorios', it: 'Compila tutti i campi obbligatori', zh: '请填写所有必填项', ja: '必須項目をすべて入力してください'))),
      );
      return;
    }

    final gasto = GastoCompartido(
      id: 'gasto_${DateTime.now().millisecondsSinceEpoch}',
      titulo: _tituloController.text.trim(),
      monto: double.tryParse(_montoController.text) ?? 0,
      categoria: _categoriaSeleccionada,
      participanteId: _participanteSeleccionado,
      fecha: DateTime.now(),
      notas: _notasController.text.trim(),
    );

    widget.onAgregar(gasto);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      child: Container(
        constraints: const BoxConstraints(maxHeight: 500, maxWidth: 400),
        child: Column(
          children: [
            AppBar(
              title: Text(_tr(es: 'Nuevo gasto', en: 'New expense', pt: 'Novo gasto', it: 'Nuova spesa', zh: '新建支出', ja: '新しい支出')),
              automaticallyImplyLeading: false,
              actions: [
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  TextField(
                    controller: _tituloController,
                    decoration: InputDecoration(
                      labelText: _tr(es: 'Título *', en: 'Title *', pt: 'Titulo *', it: 'Titolo *', zh: '标题 *', ja: 'タイトル *'),
                      hintText: _tr(es: 'Ej: Cena restaurante', en: 'Ex: Restaurant dinner', pt: 'Ex: Jantar no restaurante', it: 'Es: Cena al ristorante', zh: '例如：餐厅晚餐', ja: '例: レストランでの夕食'),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _montoController,
                    decoration: InputDecoration(
                      labelText: _tr(es: 'Monto *', en: 'Amount *', pt: 'Valor *', it: 'Importo *', zh: '金额 *', ja: '金額 *'),
                      hintText: '0.00',
                      border: OutlineInputBorder(),
                      prefixIcon: const Icon(Icons.attach_money),
                    ),
                    keyboardType: TextInputType.number,
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    value: _categoriaSeleccionada,
                    decoration: InputDecoration(
                      labelText: _tr(es: 'Categoría', en: 'Category', pt: 'Categoria', it: 'Categoria', zh: '类别', ja: 'カテゴリ'),
                      border: OutlineInputBorder(),
                    ),
                    items: _categorias.map((cat) {
                      return DropdownMenuItem(value: cat, child: Text(cat));
                    }).toList(),
                    onChanged: (value) {
                      if (value != null) {
                        setState(() => _categoriaSeleccionada = value);
                      }
                    },
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    value: _participanteSeleccionado,
                    decoration: InputDecoration(
                      labelText: _tr(es: 'Pagado por', en: 'Paid by', pt: 'Pago por', it: 'Pagato da', zh: '付款人', ja: '支払者'),
                      border: OutlineInputBorder(),
                    ),
                    items: widget.evento.participantes.map((p) {
                      return DropdownMenuItem(
                        value: p.id,
                        child: Text(p.nombre),
                      );
                    }).toList(),
                    onChanged: (value) {
                      if (value != null) {
                        setState(() => _participanteSeleccionado = value);
                      }
                    },
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _notasController,
                    decoration: InputDecoration(
                      labelText: _tr(es: 'Notas', en: 'Notes', pt: 'Notas', it: 'Note', zh: '备注', ja: 'メモ'),
                      hintText: _tr(es: 'Opcional', en: 'Optional', pt: 'Opcional', it: 'Opzionale', zh: '可选', ja: '任意'),
                      border: OutlineInputBorder(),
                    ),
                    maxLines: 2,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _agregarGasto,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0EA5A4),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                  child: Text(_tr(es: 'Agregar gasto', en: 'Add expense', pt: 'Adicionar gasto', it: 'Aggiungi spesa', zh: '添加支出', ja: '支出を追加'), style: const TextStyle(fontSize: 16)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
/// Widget para botón de app de pago
class _BotonAppPago extends StatelessWidget {
  final PaymentApp app;
  final VoidCallback onTap;

  const _BotonAppPago({
    Key? key,
    required this.app,
    required this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final info = PaymentRequestService.getPaymentAppInfo(app);
    final nombre = info['nombre'] as String;
    final icono = info['icono'] as String;
    final color = info['color'] as Color;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          border: Border.all(color: color.withOpacity(0.3)),
          borderRadius: BorderRadius.circular(12),
          color: color.withOpacity(0.05),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: color.withOpacity(0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                icono,
                style: const TextStyle(fontSize: 24),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                nombre,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
            ),
            Icon(Icons.arrow_forward_ios, size: 16, color: color),
          ],
        ),
      ),
    );
  }
}