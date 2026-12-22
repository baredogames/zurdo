import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/post.dart';
import '../services/exportar.dart';
import '../services/zurdo_service.dart';
import '../theme.dart';
import 'editar_texto.dart';
import 'post_tile.dart' show confirmBlock;

/// Menú de tres puntos de una publicación, arriba a la derecha. Es el mismo en Inicio,
/// perfil, Guardados y la pantalla «Publicación».
///  - Mía: Editar (si tiene texto propio) y Borrar.
///  - De otra persona: Denunciar y Bloquear.
///  - Para todas: Guardar foto o vídeo y Copiar texto; Fijar si es de una cuenta oficial.
class MenuPublicacion extends StatelessWidget {
  const MenuPublicacion({super.key, required this.post, this.fijada = false, this.alBorrar});

  final Post post;

  /// Es la publicación fijada arriba en Inicio (para ofrecer «Desfijar»).
  final bool fijada;

  /// Qué hacer después de borrarla (en «Publicación», volver atrás).
  final VoidCallback? alBorrar;

  @override
  Widget build(BuildContext context) {
    final service = ZurdoService.instance;
    final mia = post.authorId == service.uid;
    // Compacto, para no hacer más alta la cabecera.
    return SizedBox(
      width: 40,
      height: 28,
      child: PopupMenuButton<String>(
        padding: EdgeInsets.zero,
        iconSize: 20,
        icon: Icon(Icons.more_vert, color: ZColors.gris),
        tooltip: 'Más opciones',
        onSelected: (v) => _elegir(context, v),
        itemBuilder: (_) => [
          if (post.imageUrls.isNotEmpty)
            PopupMenuItem(
              value: 'guardar',
              child: Text(post.imageUrls.length == 1 ? 'Guardar foto' : 'Guardar fotos'),
            ),
          if (post.videoUrl != null) const PopupMenuItem(value: 'guardarVideo', child: Text('Guardar vídeo')),
          const PopupMenuItem(value: 'copiar', child: Text('Copiar texto')),
          if (mia && post.official)
            PopupMenuItem(
              value: fijada ? 'desfijar' : 'fijar',
              child: Text(fijada ? 'Desfijar' : 'Fijar arriba para todos'),
            ),
          // Un «compartido» sin texto propio no tiene nada que editar.
          if (mia && !post.isPlainRepost) const PopupMenuItem(value: 'editar', child: Text('Editar')),
          if (mia) const PopupMenuItem(value: 'borrar', child: Text('Borrar')),
          if (!mia) const PopupMenuItem(value: 'denunciar', child: Text('Denunciar')),
          if (!mia) PopupMenuItem(value: 'bloquear', child: Text('Bloquear a @${post.authorHandle}')),
        ],
      ),
    );
  }

  Future<void> _elegir(BuildContext context, String v) async {
    final service = ZurdoService.instance;
    switch (v) {
      case 'editar':
        await editarTexto(
          context,
          titulo: 'Editar publicación',
          inicial: post.text,
          maxChars: service.maxCharsPublicar,
          // Con foto, vídeo, enlace o cita, el texto puede quedar vacío.
          puedeQuedarVacio:
              post.imageUrls.isNotEmpty || post.videoUrl != null || post.link != null || post.quote != null,
          guardar: (t) => service.editPost(post, t),
        );
      case 'borrar':
        await service.deletePost(post.id);
        alBorrar?.call();
      case 'fijar' || 'desfijar':
        await service.setPinned(post, v == 'fijar');
      case 'guardar':
        await guardarFotos(context, post.imageUrls, post: post);
      case 'guardarVideo':
        await guardarVideo(context, post.videoUrl!, post: post);
      case 'copiar':
        final m = ScaffoldMessenger.maybeOf(context);
        await Clipboard.setData(ClipboardData(text: textoParaCompartir(post)));
        m?.showSnackBar(const SnackBar(content: Text('Texto copiado')));
      case 'denunciar':
        await _denunciar(context);
      case 'bloquear':
        if (context.mounted) await confirmBlock(context, post.authorId, post.authorHandle);
    }
  }

  Future<void> _denunciar(BuildContext context) async {
    const motivos = ['Spam', 'Acoso o insultos', 'Discurso de odio', 'Contenido sexual', 'Otro'];
    final motivo = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('¿Por qué denuncias esta publicación?',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
          ),
          for (final r in motivos) ListTile(title: Text(r), onTap: () => Navigator.pop(ctx, r)),
        ]),
      ),
    );
    if (motivo == null) return;
    await ZurdoService.instance.report(post, motivo);
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Gracias, revisaremos la denuncia')));
    }
  }
}
