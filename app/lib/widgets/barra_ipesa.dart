import 'package:flutter/material.dart';

import '../theme.dart';
import 'marca_rpa.dart';
import 'qr_tercero.dart';

/// La franja negra de arriba con el corte verde en diagonal a la derecha.
/// Con [conLogo], el logo de IPESA va sobre el verde.
class FranjaIpesa extends StatelessWidget {
  const FranjaIpesa({super.key, this.conLogo = true});

  final bool conLogo;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: const _PintorFranja(),
    child: !conLogo
        ? const SizedBox.expand()
        : SafeArea(
            bottom: false,
            child: Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Image.asset(
                  'assets/brand/ipesa_blanco.png',
                  height: 17,
                  color: Ipesa.negro,
                  semanticLabel: 'IPESA',
                ),
              ),
            ),
          ),
  );
}

class _PintorFranja extends CustomPainter {
  const _PintorFranja();

  /// Ancho del verde a media altura: el logo y su margen.
  static const _verde = 118.0;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Ipesa.negro);
    final medio = size.width - _verde;
    final inclinacion = size.height / 2;
    canvas.drawPath(
      Path()
        ..moveTo(medio + inclinacion, 0)
        ..lineTo(size.width, 0)
        ..lineTo(size.width, size.height)
        ..lineTo(medio - inclinacion, size.height)
        ..close(),
      Paint()..color = Ipesa.verde,
    );
  }

  @override
  bool shouldRepaint(_PintorFranja anterior) => false;
}

/// La barra de las pantallas interiores: negra, con el título en blanco y
/// el corte verde de IPESA. Con [actions] o en pantallas muy angostas el
/// verde va sin el logo, para dejarles el sitio.
class BarraIpesa extends StatelessWidget implements PreferredSizeWidget {
  const BarraIpesa({super.key, required this.title, this.actions = const []});

  final Widget title;
  final List<Widget> actions;

  @override
  Size get preferredSize => const Size.fromHeight(60);

  @override
  Widget build(BuildContext context) => AppBar(
    toolbarHeight: 60,
    titleSpacing: 0,
    title: Padding(
      // El título termina antes del verde.
      padding: EdgeInsets.only(
        left: Navigator.of(context).canPop() ? 0 : 20,
        right: actions.isEmpty ? 134 : 70,
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: title,
      ),
    ),
    actions: actions,
    actionsIconTheme: const IconThemeData(color: Ipesa.negro),
    flexibleSpace: FranjaIpesa(conLogo: actions.isEmpty),
  );
}

/// La barra de las pantallas con portada (tareas y Rastrear): lo que va a
/// la izquierda (menú o volver), la marca RPA y el logo de IPESA.
class BarraMarca extends StatelessWidget {
  const BarraMarca({
    super.key,
    required this.inicio,
    this.conRpa = true,
    this.conQr = false,
  });

  final List<Widget> inicio;

  /// En la portada de Rastrear la marca RPA ya va en grande debajo.
  final bool conRpa;

  /// El QR para el transporte tercero, en la pantalla principal de cada
  /// usuario (en el celular va en el menú, ver [PieMenu]).
  final bool conQr;

  /// Sin contar la barra de estado del celular.
  static const alto = 64.0;

  @override
  Widget build(BuildContext context) {
    final conQr = this.conQr && !BotonQrTercero.vaEnMenu(context);
    return SizedBox(
      height: alto + MediaQuery.paddingOf(context).top,
      child: Stack(
        children: [
          const Positioned.fill(child: FranjaIpesa()),
          Positioned.fill(
            child: SafeArea(
              bottom: false,
              child: Padding(
                // El QR es alto: termina antes del corte en diagonal.
                padding: EdgeInsets.only(left: 8, right: conQr ? 144 : 126),
                child: Row(
                  children: [
                    ...inicio,
                    if (conRpa) ...[
                      const SizedBox(width: 6),
                      const Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: MarcaRpa(tamano: 42, claro: true),
                        ),
                      ),
                    ] else
                      const Spacer(),
                    if (conQr) const BotonQrTercero(),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Un botón de [BarraMarca], en blanco sobre el negro.
class BotonBarra extends StatelessWidget {
  const BotonBarra({
    super.key,
    required this.ayuda,
    required this.icono,
    required this.onPressed,
  });

  final String ayuda;
  final IconData icono;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: ayuda,
    onPressed: onPressed,
    icon: Icon(icono, color: Colors.white, size: 26),
  );
}

/// Arriba del menú ☰ de todos los perfiles: la marca RPA sobre negro.
class CabeceraMenu extends StatelessWidget {
  const CabeceraMenu({super.key});

  @override
  Widget build(BuildContext context) => Container(
    color: Ipesa.negro,
    child: const SafeArea(
      bottom: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 28, 20, 28),
        child: MarcaRpa(tamano: 56, claro: true, conEslogan: true),
      ),
    ),
  );
}

/// Al pie del menú ☰: cerrar la sesión, y de quién es.
class PieMenu extends StatelessWidget {
  const PieMenu({
    super.key,
    required this.nombre,
    required this.cargo,
    required this.onCerrarSesion,
  });

  final String nombre;
  final String cargo;
  final VoidCallback onCerrarSesion;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Divider(height: 1),
      SafeArea(
        top: false,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 4,
          ),
          leading: const Icon(Icons.logout, color: Ipesa.textoSuave),
          title: const Text('Cerrar sesión'),
          subtitle: Text(
            // "Administrador Ipesa" ya dice su cargo.
            nombre.isEmpty
                ? cargo
                : nombre.toLowerCase().contains(cargo.toLowerCase())
                ? nombre
                : '$nombre · $cargo',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12.5, color: Ipesa.textoSuave),
          ),
          trailing: BotonQrTercero.vaEnMenu(context)
              ? const BotonQrTercero(enMenu: true)
              : null,
          onTap: onCerrarSesion,
        ),
      ),
    ],
  );
}

/// En la PC, lo de los formularios no se estira de lado a lado: va al
/// centro. [abajo] es para lo que está fijo al pie (toma solo su alto).
class AnchoComodo extends StatelessWidget {
  const AnchoComodo({super.key, required this.child, this.abajo = false});

  final Widget child;
  final bool abajo;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    heightFactor: abajo ? 1 : null,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 760),
      child: SizedBox(width: double.infinity, child: child),
    ),
  );
}
