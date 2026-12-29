import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/agencia.dart';
import '../theme.dart';
import 'capa_agencias.dart';

/// La ficha de una agencia, o la lista de las que están juntas en el mapa.
void verAgencias(BuildContext context, List<Agencia> agencias) {
  final orden = buscarAgencias(agencias, '').encontradas;
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (hoja) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(hoja).height * .7,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          children: [
            if (orden.length > 1)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '${orden.length} agencias en esta zona',
                  style: Theme.of(hoja).textTheme.titleMedium,
                ),
              ),
            for (final a in orden) FichaAgencia(a),
          ],
        ),
      ),
    ),
  );
}

/// Busca entre todas las agencias, por nombre o por destino. Devuelve la que
/// se pidió ver en el mapa.
Future<Agencia?> elegirAgencia(BuildContext context, List<Agencia> agencias) =>
    showModalBottomSheet<Agencia>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _Buscador(agencias),
    );

class _Buscador extends StatefulWidget {
  const _Buscador(this.agencias);

  final List<Agencia> agencias;

  @override
  State<_Buscador> createState() => _BuscadorState();
}

class _BuscadorState extends State<_Buscador> {
  String _texto = '';
  String? _distrito;

  late final _distritos = {
    for (final a in widget.agencias)
      if (a.distrito.isNotEmpty) a.distrito,
  }.toList()..sort();

  @override
  Widget build(BuildContext context) {
    final (:encontradas, :aTodoElPais) = buscarAgencias(
      widget.agencias,
      _texto,
      distrito: _distrito,
    );
    final cuantas = encontradas.length;
    final fichas = <Widget>[
      _Nota(switch (cuantas) {
        0 when aTodoElPais.isEmpty => 'Ninguna agencia coincide.',
        0 => 'Ninguna lo tiene anotado.',
        1 => '1 agencia',
        _ => '$cuantas agencias',
      }),
      for (final a in encontradas) _ficha(a),
      if (aTodoElPais.isNotEmpty) ...[
        const SizedBox(height: 8),
        const _Nota('Estas van a todo el país: pregunta si llegan'),
        for (final a in aTodoElPais) _ficha(a),
      ],
    ];
    return Padding(
      // El teclado no tapa la lista.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .8,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: TextField(
                onChanged: (v) => setState(() => _texto = v),
                decoration: const InputDecoration(
                  hintText: 'Agencia o destino, por ejemplo Cusco',
                  prefixIcon: Icon(Icons.search),
                  contentPadding: EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _opcion('Todos', null),
                  for (final d in _distritos) _opcion(d, d),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                itemCount: fichas.length,
                itemBuilder: (_, i) => fichas[i],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _ficha(Agencia a) =>
      FichaAgencia(a, alVerEnMapa: () => Navigator.of(context).pop(a));

  Widget _opcion(String nombre, String? distrito) {
    final elegido = _distrito == distrito;
    return ChoiceChip(
      label: Text(nombre),
      selected: elegido,
      showCheckmark: false,
      selectedColor: Ipesa.negro,
      labelStyle: TextStyle(
        fontFamily: Ipesa.fuenteTexto,
        fontWeight: FontWeight.w600,
        color: elegido ? Colors.white : Ipesa.texto,
      ),
      onSelected: (_) => setState(() => _distrito = distrito),
    );
  }
}

class _Nota extends StatelessWidget {
  const _Nota(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Text(
      texto,
      style: const TextStyle(
        color: Ipesa.textoSuave,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

/// Una agencia con todo lo que se sabe de ella.
class FichaAgencia extends StatelessWidget {
  const FichaAgencia(this.agencia, {super.key, this.alVerEnMapa});

  final Agencia agencia;
  final VoidCallback? alVerEnMapa;

  @override
  Widget build(BuildContext context) {
    final a = agencia;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Ipesa.borde)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2, right: 12),
            child: PuntoAgencia(tamano: 26),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  a.nombre,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (a.donde.isNotEmpty)
                  Text(
                    a.donde,
                    style: const TextStyle(color: Ipesa.textoSuave),
                  ),
                if (a.destinos.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text.rich(
                      TextSpan(
                        children: [
                          const TextSpan(
                            text: 'Destinos: ',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                          TextSpan(text: a.destinos),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 18,
                  children: [
                    if (a.telefono.isNotEmpty)
                      _Accion(
                        Icons.call_rounded,
                        a.telefono,
                        () => launchUrl(a.llamada, webOnlyWindowName: '_self'),
                      ),
                    if (alVerEnMapa != null)
                      _Accion(
                        Icons.location_on_rounded,
                        'Ver en el mapa',
                        alVerEnMapa!,
                      ),
                    _Accion(
                      Icons.open_in_new_rounded,
                      'Google Maps',
                      () => launchUrl(
                        a.enGoogleMaps,
                        mode: LaunchMode.externalApplication,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Accion extends StatelessWidget {
  const _Accion(this.icono, this.texto, this.alTocar);

  final IconData icono;
  final String texto;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    style: TextButton.styleFrom(
      padding: EdgeInsets.zero,
      minimumSize: const Size(0, 40),
      foregroundColor: Ipesa.verdeTexto,
    ),
    onPressed: alTocar,
    icon: Icon(icono, size: 17),
    label: Text(texto),
  );
}
