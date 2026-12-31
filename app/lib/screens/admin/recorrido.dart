part of 'dashboard.dart';

/// Un almacén, o uno de sus usuarios, en el periodo: qué recepcionó y qué
/// pasó después con eso.
class FilaAlmacen {
  FilaAlmacen(this.nombre);

  final String nombre;
  final List<Guia> guias = [];
  int entregadas = 0;
  int rechazadas = 0;

  /// Los usuarios del almacén que recepcionaron, del que más al que menos.
  List<FilaAlmacen> usuarios = [];

  void _sumar(Guia g) {
    guias.add(g);
    if (g.estado.esFinal) entregadas++;
    if (g.estado == EstadoGuia.rechazado) rechazadas++;
  }

  int get recepcionadas => guias.length;
  int get porEntregar => recepcionadas - entregadas - rechazadas;
}

/// Dónde está cada guía del periodo: en ruta, recepcionada en un almacén,
/// entregada o rechazada. Cada guía cuenta en un solo paso, así que los
/// cuatro suman lo que salió.
class RecorridoGuias {
  RecorridoGuias._();

  factory RecorridoGuias.calcular(
    Iterable<Guia> todas,
    PeriodoResumen periodo, {
    required DateTime ahora,
    Map<String, String> almaceneros = const {},
  }) {
    final r = RecorridoGuias._();
    final nombres = <String, String>{};
    final almacenPorUsuario = <String, String>{};
    almaceneros.forEach((usuario, almacen) {
      final clave = usuario.trim().toLowerCase();
      nombres[clave] = usuario.trim();
      if (almacen.trim().isNotEmpty) almacenPorUsuario[clave] = almacen.trim();
    });
    String numero(Guia g) =>
        g.numeroGuia.replaceAll(RegExp(r'\s+'), '').toUpperCase();

    final registradas = <String, List<Guia>>{};
    final soloRecibidas = <String, Guia>{};
    for (final g in todas) {
      if (!g.soloRecepcion) {
        (registradas[numero(g)] ??= []).add(g);
        continue;
      }
      // Recepcionada otra vez (regularización): vale la última.
      final otra = soloRecibidas[numero(g)];
      if (otra == null || g.recepcionFecha!.isAfter(otra.recepcionFecha!)) {
        soloRecibidas[numero(g)] = g;
      }
    }

    // Si el almacén la registró después para entregarla, es la misma guía
    // que continúa: cuenta la entrega y se le reconoce al almacén.
    final almacenDe = <String, String>{};
    final sueltas = <Guia>[];
    soloRecibidas.forEach((n, g) {
      final sigue = [
        for (final s in registradas[n] ?? const <Guia>[])
          if (!s.fechaCreacion.isBefore(g.recepcionFecha!)) s,
      ];
      if (sigue.isEmpty) {
        sueltas.add(g);
      } else {
        for (final s in sigue) {
          almacenDe[s.clave] = g.recepcionPor;
        }
      }
    });

    final (desde, hasta) = periodo.dias(ahora);
    final almacenes = <String, FilaAlmacen>{};
    void sumar(Guia g) {
      // Con un transporte de carga no hay entrega: no es de este flujo.
      if (g.estado == EstadoGuia.despachado) return;
      r.guias.add(g);
      switch (g.estado.grupo) {
        case GrupoEstado.entregado:
          r.entregadas.add(g);
        case GrupoEstado.rechazado:
          r.rechazadas.add(g);
        case GrupoEstado.despachado:
          break;
        case GrupoEstado.enRuta:
        case GrupoEstado.trasbordo:
          (g.recepcionada ? r.recepcionadas : r.enRuta).add(g);
      }
      final almacen = g.recepcionada ? g.recepcionPor : almacenDe[g.clave];
      if (almacen == null) return;
      final anotado = almacen.trim().isEmpty ? 'Sin usuario' : almacen.trim();
      // Como está en la lista de usuarios.
      final usuario = nombres[anotado.toLowerCase()] ?? anotado;
      final nombre =
          almacenPorUsuario[usuario.toLowerCase()] ?? sedeDe(usuario);
      final fila = almacenes.putIfAbsent(
        nombre.toLowerCase(),
        () => FilaAlmacen(nombre),
      ).._sumar(g);
      final suyo = fila.usuarios.firstWhere(
        (u) => u.nombre.toLowerCase() == usuario.toLowerCase(),
        orElse: () {
          final nuevo = FilaAlmacen(usuario);
          fila.usuarios.add(nuevo);
          return nuevo;
        },
      );
      suyo._sumar(g);
    }

    for (final g in registradas.values.expand((l) => l)) {
      if (periodo.incluye(g, ahora)) sumar(g);
    }
    // Las que solo tienen la recepción van por el día en que llegaron: no
    // se cierran en la app, y si no se quedarían en "Hoy" para siempre.
    for (final g in sueltas) {
      final f = g.recepcionFecha!.toLocal();
      final dia = DateTime(f.year, f.month, f.day);
      if (!dia.isBefore(desde) && !dia.isAfter(hasta)) sumar(g);
    }
    if (periodo.esHoy) {
      r.deAntes = r.guias
          .where((g) => g.fechaCreacion.toLocal().isBefore(desde))
          .length;
    }
    r.atrasadas = r.enRuta
        .where((g) => ahora.difference(g.fechaCreacion) > limiteAtraso)
        .length;
    r.almacenes = almacenes.values.toList()
      ..sort((a, b) {
        final porFaltar = b.porEntregar.compareTo(a.porEntregar);
        return porFaltar != 0
            ? porFaltar
            : b.recepcionadas.compareTo(a.recepcionadas);
      });
    for (final a in r.almacenes) {
      a.usuarios.sort((x, y) => y.recepcionadas.compareTo(x.recepcionadas));
    }
    r.sinRecepcion = {
      for (final a in almacenPorUsuario.values)
        if (!almacenes.containsKey(a.toLowerCase())) a,
    }.toList()..sort();
    return r;
  }

  final List<Guia> guias = [];
  final List<Guia> enRuta = [];
  final List<Guia> recepcionadas = [];
  final List<Guia> entregadas = [];
  final List<Guia> rechazadas = [];

  /// En ruta con más de [limiteAtraso].
  int atrasadas = 0;

  /// En "Hoy", las que salieron otro día y siguen en curso o cerraron hoy.
  int deAntes = 0;

  /// Del que más tiene por entregar al que menos.
  List<FilaAlmacen> almacenes = [];

  /// Los almacenes que no recepcionaron nada.
  List<String> sinRecepcion = [];

  String parte(List<Guia> lista) => guias.isEmpty
      ? ''
      : '${_porcentaje(lista.length / guias.length)} del total';
}

/// El recorrido en flechas: Salieron › En ruta › Recepcionadas ›
/// Entregadas, y aparte las rechazadas. Tocar una muestra sus guías.
class _Flujo extends StatelessWidget {
  const _Flujo({
    required this.recorrido,
    required this.clientes,
    required this.onVer,
  });

  final RecorridoGuias recorrido;
  final int clientes;
  final void Function(String titulo, List<Guia> guias) onVer;

  @override
  Widget build(BuildContext context) {
    final r = recorrido;
    final enAlmacen = r.recepcionadas.toSet();
    final almacenes = r.almacenes
        .where((a) => a.guias.any(enAlmacen.contains))
        .length;
    final pasos = [
      (
        'Salieron',
        r.guias,
        r.deAntes == 0
            ? ''
            : r.deAntes == 1
            ? '1 de días anteriores'
            : '${r.deAntes} de días anteriores',
      ),
      (
        'En ruta',
        r.enRuta,
        r.atrasadas == 0 ? r.parte(r.enRuta) : '${r.atrasadas} con más de 24 h',
      ),
      (
        'Recepcionadas',
        r.recepcionadas,
        almacenes == 0
            ? r.parte(r.recepcionadas)
            : 'en $almacenes ${almacenes == 1 ? 'almacén' : 'almacenes'}',
      ),
      (
        'Entregadas',
        r.entregadas,
        clientes == 0
            ? r.parte(r.entregadas)
            : 'a ${_plural(clientes, 'cliente')}',
      ),
    ];
    return LayoutBuilder(
      builder: (context, c) {
        final ancho = c.maxWidth >= 760;
        final flechas = [
          for (var i = 0; i < pasos.length; i++)
            _Paso(
              titulo: pasos[i].$1,
              cantidad: pasos[i].$2.length,
              detalle: pasos[i].$3,
              verde: i == pasos.length - 1,
              primero: i == 0,
              ultimo: i == pasos.length - 1,
              acostado: ancho,
              onTap: () => onVer(pasos[i].$1, pasos[i].$2),
            ),
        ];
        final rechazadas = _Rechazadas(
          cantidad: r.rechazadas.length,
          detalle: r.parte(r.rechazadas),
          acostado: ancho,
          onTap: () => onVer('Rechazadas', r.rechazadas),
        );
        if (ancho) {
          return SizedBox(
            height: 116,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final f in flechas) Expanded(flex: 5, child: f),
                const SizedBox(width: 12),
                Expanded(flex: 4, child: rechazadas),
              ],
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [...flechas, const SizedBox(height: 10), rechazadas],
        );
      },
    );
  }
}

class _Paso extends StatelessWidget {
  const _Paso({
    required this.titulo,
    required this.cantidad,
    required this.detalle,
    required this.verde,
    required this.primero,
    required this.ultimo,
    required this.acostado,
    required this.onTap,
  });

  final String titulo;
  final int cantidad;
  final String detalle;
  final bool verde;
  final bool primero;
  final bool ultimo;

  /// Flechas de izquierda a derecha (computadora); si no, hacia abajo.
  final bool acostado;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tinta = verde ? Ipesa.negro : Colors.white;
    final suave = verde ? Ipesa.negro : Ipesa.suaveSobreNegro;
    final nombre = Text(
      titulo,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: tinta),
    );
    final nota = Text(
      detalle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 13, color: suave),
    );
    final cifra = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(
        '$cantidad',
        style: Ipesa.titulo(acostado ? 38 : 30, color: tinta),
      ),
    );
    return Semantics(
      button: true,
      child: _Tocable(
        onTap: onTap,
        child: CustomPaint(
          painter: _PintorFlecha(
            color: verde ? Ipesa.verde : Ipesa.negro,
            entra: !primero,
            sale: !ultimo,
            acostado: acostado,
          ),
          child: acostado
              ? Padding(
                  padding: EdgeInsets.fromLTRB(primero ? 18 : 40, 0, 8, 0),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      nombre,
                      Flexible(child: cifra),
                      nota,
                    ],
                  ),
                )
              : Padding(
                  padding: EdgeInsets.fromLTRB(18, primero ? 14 : 20, 18, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [nombre, if (detalle.isNotEmpty) nota],
                        ),
                      ),
                      const SizedBox(width: 12),
                      cifra,
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

/// Un bloque que termina en punta y deja entrar la punta del anterior.
class _PintorFlecha extends CustomPainter {
  const _PintorFlecha({
    required this.color,
    required this.entra,
    required this.sale,
    required this.acostado,
  });

  final Color color;
  final bool entra;
  final bool sale;
  final bool acostado;

  @override
  void paint(Canvas canvas, Size s) {
    const hueco = 5.0;
    final Path p;
    if (acostado) {
      // La punta se mete en el bloque siguiente.
      const punta = 22.0;
      final x0 = entra ? hueco : 0.0;
      p = Path()
        ..moveTo(x0, 0)
        ..lineTo(s.width, 0)
        ..lineTo(s.width + (sale ? punta : 0), s.height / 2)
        ..lineTo(s.width, s.height)
        ..lineTo(x0, s.height);
      if (entra) p.lineTo(x0 + punta, s.height / 2);
    } else {
      const punta = 9.0;
      const medio = 16.0;
      const x = 36.0;
      final y0 = entra ? hueco : 0.0;
      p = Path()..moveTo(0, y0);
      if (entra) {
        p
          ..lineTo(x - medio, y0)
          ..lineTo(x, y0 + punta)
          ..lineTo(x + medio, y0);
      }
      p
        ..lineTo(s.width, y0)
        ..lineTo(s.width, s.height);
      if (sale) {
        p
          ..lineTo(x + medio, s.height)
          ..lineTo(x, s.height + punta)
          ..lineTo(x - medio, s.height);
      }
      p.lineTo(0, s.height);
    }
    canvas.drawPath(p..close(), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_PintorFlecha o) =>
      o.color != color ||
      o.entra != entra ||
      o.sale != sale ||
      o.acostado != acostado;
}

class _Rechazadas extends StatelessWidget {
  const _Rechazadas({
    required this.cantidad,
    required this.detalle,
    required this.acostado,
    required this.onTap,
  });

  final int cantidad;
  final String detalle;
  final bool acostado;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const nombre = Text(
      'Rechazadas',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w700,
        color: Ipesa.texto,
      ),
    );
    final nota = Text(
      detalle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 13, color: Ipesa.textoSuave),
    );
    final cifra = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(
        '$cantidad',
        style: Ipesa.titulo(acostado ? 38 : 30, color: Ipesa.texto),
      ),
    );
    return Semantics(
      button: true,
      child: _Tocable(
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: 16,
            vertical: acostado ? 0 : 12,
          ),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(left: BorderSide(color: _colorRechazado, width: 5)),
          ),
          child: acostado
              ? Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    nombre,
                    Flexible(child: cifra),
                    nota,
                  ],
                )
              : Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [nombre, if (detalle.isNotEmpty) nota],
                      ),
                    ),
                    cifra,
                  ],
                ),
        ),
      ),
    );
  }
}

/// Lo que recepcionó cada almacén, con sus usuarios debajo, y cuánto de eso
/// ya se entregó.
class _PorAlmacen extends StatelessWidget {
  const _PorAlmacen({
    required this.almacenes,
    required this.sinRecepcion,
    required this.enTabla,
    required this.onVer,
  });

  final List<FilaAlmacen> almacenes;
  final List<String> sinRecepcion;

  /// En columnas (computadora); si no, cada uno con su barra debajo.
  final bool enTabla;
  final void Function(String titulo, List<Guia> guias) onVer;

  static const _numero = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w700,
    color: Ipesa.texto,
  );
  static const _suave = TextStyle(fontSize: 13, color: Ipesa.textoSuave);

  @override
  Widget build(BuildContext context) {
    return _Tarjeta(
      titulo: 'Por almacén',
      subtitulo: 'Lo que recepcionó cada almacén y cada usuario',
      child: almacenes.isEmpty
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'Ningún almacén ha recepcionado guías en este periodo.',
                style: TextStyle(color: Ipesa.textoSuave),
              ),
            )
          : !enTabla
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (final a in almacenes) _enCelular(a), ?_faltan()],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _fila(
                  const Text('Almacén', style: _suave),
                  const Text('Recepcionadas', style: _suave),
                  const Text('Entregadas', style: _suave),
                  const SizedBox(),
                  const Text('Por entregar', style: _suave),
                ),
                for (final a in almacenes) ...[
                  _Tocable(
                    onTap: () => onVer(a.nombre, a.guias),
                    child: _fila(
                      _nombre(a),
                      Text('${a.recepcionadas}', style: _numero),
                      Text('${a.entregadas}', style: _numero),
                      _barra(a),
                      Text('${a.porEntregar}', style: _numero),
                    ),
                  ),
                  for (final u in a.usuarios)
                    _Tocable(
                      onTap: () => onVer(u.nombre, u.guias),
                      child: _fila(
                        Padding(
                          padding: const EdgeInsets.only(left: 18),
                          child: _nombreUsuario(u),
                        ),
                        Text('${u.recepcionadas}', style: _deUsuario),
                        Text('${u.entregadas}', style: _deUsuario),
                        const SizedBox(),
                        Text('${u.porEntregar}', style: _deUsuario),
                      ),
                    ),
                ],
                ?_faltan(),
              ],
            ),
    );
  }

  static const _deUsuario = TextStyle(fontSize: 14, color: Ipesa.texto);

  Widget _nombreUsuario(FilaAlmacen u) => Text(
    u.nombre,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: _deUsuario,
  );

  /// Los que no recepcionaron nada, para saber a quién pedírselo.
  Widget? _faltan() => sinRecepcion.isEmpty
      ? null
      : Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            'Sin recepciones: ${sinRecepcion.join(', ')}',
            style: _suave,
          ),
        );

  Widget _nombre(FilaAlmacen a) => Text(
    a.nombre,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: const TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w600,
      color: Ipesa.texto,
    ),
  );

  Widget _barra(FilaAlmacen a) =>
      _BarraAvance(a.recepcionadas == 0 ? 0 : a.entregadas / a.recepcionadas);

  Widget _fila(
    Widget nombre,
    Widget recibidas,
    Widget entregadas,
    Widget barra,
    Widget faltan,
  ) => Container(
    padding: const EdgeInsets.symmetric(vertical: 10),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: Ipesa.segmento)),
    ),
    child: Row(
      children: [
        Expanded(flex: 5, child: nombre),
        SizedBox(
          width: 104,
          child: Align(alignment: Alignment.centerRight, child: recibidas),
        ),
        SizedBox(
          width: 88,
          child: Align(alignment: Alignment.centerRight, child: entregadas),
        ),
        const SizedBox(width: 16),
        Expanded(flex: 3, child: barra),
        SizedBox(
          width: 98,
          child: Align(alignment: Alignment.centerRight, child: faltan),
        ),
      ],
    ),
  );

  Widget _enCelular(FilaAlmacen a) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _resumen(a),
        const SizedBox(height: 4),
        for (final u in a.usuarios)
          _Tocable(
            onTap: () => onVer(u.nombre, u.guias),
            child: Container(
              margin: const EdgeInsets.only(left: 4),
              padding: const EdgeInsets.fromLTRB(12, 6, 0, 6),
              decoration: const BoxDecoration(
                border: Border(left: BorderSide(color: Ipesa.borde, width: 2)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: _nombreUsuario(u)),
                      const SizedBox(width: 12),
                      Text(
                        _plural(u.recepcionadas, 'recepcionada'),
                        style: _deUsuario,
                      ),
                    ],
                  ),
                  Text(
                    '${_plural(u.entregadas, 'entregada')} · '
                    '${u.porEntregar} por entregar',
                    style: _suave,
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );

  Widget _resumen(FilaAlmacen a) => _Tocable(
    onTap: () => onVer(a.nombre, a.guias),
    child: Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: _nombre(a)),
              const SizedBox(width: 12),
              Text('${a.porEntregar} por entregar', style: _numero),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '${_plural(a.recepcionadas, 'recepcionada')} · '
            '${_plural(a.entregadas, 'entregada')}',
            style: _suave,
          ),
          const SizedBox(height: 6),
          _barra(a),
        ],
      ),
    ),
  );
}

/// Cuánto va de un total: verde sobre gris.
class _BarraAvance extends StatelessWidget {
  const _BarraAvance(this.fraccion, {this.color = Ipesa.verde, this.alto = 10});

  final double fraccion;
  final Color color;
  final double alto;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: const BorderRadius.horizontal(right: Radius.circular(4)),
    child: SizedBox(
      height: alto,
      child: Stack(
        children: [
          Container(color: Ipesa.segmento),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: fraccion.clamp(0, 1).toDouble()),
            duration: _duracion(context, 700),
            curve: Curves.easeOutCubic,
            builder: (context, ancho, barra) =>
                FractionallySizedBox(widthFactor: ancho, child: barra),
            child: Container(color: color),
          ),
        ],
      ),
    ),
  );
}
