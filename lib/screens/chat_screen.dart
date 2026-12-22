import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../models/chat.dart';
import '../services/zurdo_service.dart';
import '../theme.dart';
import '../widgets/post_tile.dart';
import 'profile_screen.dart';

/// Conversación privada con otra persona.
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.otherId});
  final String otherId;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _service = ZurdoService.instance;
  late final _chatId = _service.chatIdWith(widget.otherId);
  late final _user = _service.user(widget.otherId);
  late final _messages = _service.messages(_chatId);
  late final _mutual = _service.isMutual(widget.otherId);
  final _text = TextEditingController();
  StreamSubscription<Chat?>? _chatSub;
  bool _enviando = false;

  /// Foto elegida, pendiente de enviar, y sus bytes para la vista previa.
  XFile? _foto;
  Uint8List? _vistaPrevia;

  @override
  void initState() {
    super.initState();
    // Mientras la conversación está abierta, lo que llega queda leído.
    _chatSub = _service.chat(_chatId).listen((c) {
      if (c != null && c.unreadFor(_service.uid)) _service.markChatRead(_chatId);
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _chatSub?.cancel();
    _text.dispose();
    super.dispose();
  }

  /// Opciones de un mensaje: pulsación larga en el móvil, o clic derecho en la web.
  Future<void> _opciones(Message m, {required bool mine}) async {
    final texto = m.visibleText;
    if (!mine && texto.isEmpty) return;
    final v = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (texto.isNotEmpty)
            ListTile(
              leading: const Icon(Icons.copy),
              title: const Text('Copiar texto'),
              onTap: () => Navigator.pop(ctx, 'copiar'),
            ),
          if (mine)
            ListTile(
              leading: Icon(Icons.delete_outline, color: ZColors.rojo),
              title: Text('Eliminar para todos', style: TextStyle(color: ZColors.rojo)),
              onTap: () => Navigator.pop(ctx, 'eliminar'),
            ),
        ]),
      ),
    );
    if (!mounted) return;
    if (v == 'copiar') {
      await Clipboard.setData(ClipboardData(text: texto));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Texto copiado')));
      }
    } else if (v == 'eliminar') {
      await _eliminar(m);
    }
  }

  Future<void> _eliminar(Message m) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Eliminar para todos?'),
        content: const Text('El mensaje desaparecerá también para la otra persona. '
            'En su lugar se verá «Mensaje eliminado». No se puede deshacer.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: ZColors.rojo),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _service.deleteMessageForAll(_chatId, m);
    } catch (e) {
      debugPrint('Chat: no se pudo eliminar el mensaje: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No se pudo eliminar el mensaje. Inténtalo de nuevo.')));
      }
    }
  }

  Future<void> _elegirFoto() async {
    try {
      final f = await _service.pickImage();
      if (f == null) return;
      final bytes = await f.readAsBytes();
      if (!mounted) return;
      setState(() {
        _foto = f;
        _vistaPrevia = bytes;
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('No se pudo abrir esa foto')));
      }
    }
  }

  void _quitarFoto() => setState(() {
        _foto = null;
        _vistaPrevia = null;
      });

  Future<void> _enviar() async {
    final t = _text.text.trim();
    final foto = _foto;
    if ((t.isEmpty && foto == null) || _enviando) return;
    setState(() => _enviando = true);
    try {
      await _service.sendMessage(widget.otherId, t, image: foto);
      if (!mounted) return;
      _text.clear();
      _quitarFoto();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = _service.uid;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: StreamBuilder<Map<String, dynamic>?>(
          stream: _user,
          builder: (context, snap) {
            final u = snap.data;
            final name = u?['name'] as String? ?? '';
            final handle = u?['handle'] as String? ?? '';
            return InkWell(
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => ProfileScreen(userId: widget.otherId, showBack: true))),
              child: Row(children: [
                Avatar(name: name, handle: handle, radius: 18, photoUrl: u?['photoUrl'] as String?),
                const SizedBox(width: 10),
                Flexible(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name, overflow: TextOverflow.ellipsis, style: zTitle(17)),
                    if (handle.isNotEmpty)
                      Text('@$handle', style: TextStyle(fontSize: 13, color: ZColors.gris)),
                  ]),
                ),
              ]),
            );
          },
        ),
        bottom: const PreferredSize(preferredSize: Size.fromHeight(1), child: Divider(height: 1)),
      ),
      body: Column(children: [
        Expanded(
          child: StreamBuilder<List<Message>>(
            stream: _messages,
            builder: (context, snap) {
              if (snap.hasError) {
                return Center(
                    child: Padding(padding: const EdgeInsets.all(24), child: Text('Error: ${snap.error}')));
              }
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final list = snap.data!;
              if (list.isEmpty) {
                return Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Text('Aún no os habéis escrito. ¡Saluda!',
                        textAlign: TextAlign.center, style: TextStyle(color: ZColors.gris)),
                  ),
                );
              }
              // La lista viene del más nuevo al más antiguo: la pintamos al revés.
              return ListView.builder(
                reverse: true,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                itemCount: list.length,
                itemBuilder: (_, i) => _Burbuja(
                  message: list[i],
                  mine: list[i].from == me,
                  onOpciones: list[i].eliminado ? null : () => _opciones(list[i], mine: list[i].from == me),
                ),
              );
            },
          ),
        ),
        const Divider(height: 1),
        SafeArea(
          top: false,
          child: ValueListenableBuilder<Set<String>>(
            valueListenable: _service.blocked,
            builder: (context, blocked, _) => StreamBuilder<bool>(
              stream: _mutual,
              builder: (context, snap) {
                if (blocked.contains(widget.otherId)) {
                  return const _Aviso('Has bloqueado a esta persona.');
                }
                if (!snap.hasData) return const SizedBox(height: 56);
                if (!snap.data!) {
                  return const _Aviso('Solo podéis escribiros si os seguís mutuamente.');
                }
                final previa = _vistaPrevia;
                final entrada = Padding(
                  // Con clave para no perder el teclado al poner o quitar la foto.
                  key: const ValueKey('entrada'),
                  padding: const EdgeInsets.fromLTRB(4, 8, 8, 8),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    IconButton(
                      tooltip: 'Enviar una foto',
                      onPressed: _enviando ? null : _elegirFoto,
                      icon: Icon(Icons.image_outlined, color: ZColors.morado),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _text,
                        minLines: 1,
                        maxLines: 5,
                        maxLength: ZurdoService.maxMessageChars,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: InputDecoration(
                          hintText: 'Escribe un mensaje',
                          counterText: '',
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.all(Radius.circular(24))),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.all(Radius.circular(24)),
                            borderSide: BorderSide(color: ZColors.morado, width: 2),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton.filled(
                      style: IconButton.styleFrom(backgroundColor: ZColors.rojo),
                      tooltip: 'Enviar',
                      onPressed: _enviando ? null : _enviar,
                      icon: _enviando
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.send, color: Colors.white),
                    ),
                  ]),
                );
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (previa != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                        child: Stack(children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.memory(previa, width: 110, height: 110, fit: BoxFit.cover),
                          ),
                          Positioned(
                            top: 4,
                            right: 4,
                            child: IconButton.filled(
                              style: IconButton.styleFrom(
                                  backgroundColor: Colors.black54, minimumSize: const Size(32, 32)),
                              padding: EdgeInsets.zero,
                              iconSize: 18,
                              tooltip: 'Quitar foto',
                              onPressed: _enviando ? null : _quitarFoto,
                              icon: const Icon(Icons.close, color: Colors.white),
                            ),
                          ),
                        ]),
                      ),
                    entrada,
                  ],
                );
              },
            ),
          ),
        ),
      ]),
    );
  }
}

class _Aviso extends StatelessWidget {
  const _Aviso(this.texto);
  final String texto;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(16),
        child: Text(texto, textAlign: TextAlign.center, style: TextStyle(color: ZColors.gris)),
      );
}

class _Burbuja extends StatelessWidget {
  const _Burbuja({required this.message, required this.mine, this.onOpciones});
  final Message message;
  final bool mine;

  /// Abre las opciones del mensaje (null si no tiene: p. ej. ya eliminado).
  final VoidCallback? onOpciones;

  @override
  Widget build(BuildContext context) {
    final ancho = MediaQuery.sizeOf(context).width * 0.75;
    if (message.eliminado) return _eliminado(ancho);
    final foto = message.imageUrl;
    final texto = message.visibleText;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        // Pulsación larga en el móvil; clic derecho en la web y el escritorio.
        onLongPress: onOpciones,
        onSecondaryTap: onOpciones,
        child: Container(
        constraints: BoxConstraints(maxWidth: ancho),
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
        decoration: BoxDecoration(
          color: mine ? ZColors.rojo : ZColors.crema,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(mine ? 18 : 4),
            bottomRight: Radius.circular(mine ? 4 : 18),
          ),
        ),
        child: Column(
          crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            if (foto != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: _FotoMensaje(url: foto),
              ),
            // Texto normal (no seleccionable) para que la pulsación larga abra el
            // menú; «Copiar texto» está en ese menú.
            if (texto.isNotEmpty)
              Text(texto,
                  style:
                      TextStyle(fontSize: 15, height: 1.3, color: mine ? Colors.white : ZColors.tinta)),
            const SizedBox(height: 2),
            Text(timeAgo(message.createdAt),
                style: TextStyle(fontSize: 11, color: mine ? Colors.white70 : ZColors.gris)),
          ],
        ),
        ),
      ),
    );
  }

  /// Hueco de un mensaje eliminado: igual para las dos personas, sin color de remitente.
  Widget _eliminado(double ancho) => Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          constraints: BoxConstraints(maxWidth: ancho),
          margin: const EdgeInsets.symmetric(vertical: 3),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          decoration: BoxDecoration(
            border: Border.all(color: ZColors.linea),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.block, size: 15, color: ZColors.gris),
                const SizedBox(width: 6),
                Text(Message.textoEliminado,
                    style: TextStyle(fontSize: 14, fontStyle: FontStyle.italic, color: ZColors.gris)),
              ]),
              const SizedBox(height: 2),
              Text(timeAgo(message.createdAt), style: TextStyle(fontSize: 11, color: ZColors.gris)),
            ],
          ),
        ),
      );
}

/// Foto dentro de un mensaje. Al tocarla se abre a pantalla completa.
class _FotoMensaje extends StatelessWidget {
  const _FotoMensaje({required this.url});
  final String url;

  static Widget _hueco(Widget child) => Container(
      width: 200, height: 150, color: ZColors.linea, alignment: Alignment.center, child: child);

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: () => Navigator.of(context).push(
            MaterialPageRoute(fullscreenDialog: true, builder: (_) => PhotoViewer(urls: [url]))),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320, maxHeight: 320),
            child: Image.network(
              url,
              webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
              fit: BoxFit.contain,
              cacheWidth: 900,
              loadingBuilder: (_, child, progress) => progress == null
                  ? child
                  : _hueco(const CircularProgressIndicator(strokeWidth: 2)),
              errorBuilder: (_, __, ___) =>
                  _hueco(Icon(Icons.broken_image_outlined, color: ZColors.gris)),
            ),
          ),
        ),
      );
}
