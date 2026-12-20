import 'package:flutter/material.dart';

import '../services/zurdo_service.dart';
import '../theme.dart';
import '../widgets/post_tile.dart';

/// Publicaciones guardadas (marcadores). Solo las ve su dueño.
class GuardadosScreen extends StatefulWidget {
  const GuardadosScreen({super.key});

  @override
  State<GuardadosScreen> createState() => _GuardadosScreenState();
}

class _GuardadosScreenState extends State<GuardadosScreen> {
  late final _stream = ZurdoService.instance.postsGuardados();

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Guardados', style: zTitle(22)),
            Text('Solo tú los ves', style: TextStyle(fontSize: 13, color: ZColors.gris)),
          ]),
        ),
        body: PostList(
          stream: _stream,
          emptyText: 'Aún no has guardado nada. Toca el marcador de una publicación para guardarla aquí.',
        ),
      );
}
