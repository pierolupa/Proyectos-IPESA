import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ipesa_guias/screens/transportista/camara_guias_screen.dart';
import 'package:ipesa_guias/services/camara.dart';

final fotoDePrueba = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

/// La cámara del celular de mentira: cada toque da la misma foto.
class CamaraDePrueba implements Camara {
  bool permiso = true;
  bool cerrada = false;

  @override
  Future<void> abrir() async {
    if (!permiso) throw StateError('NotAllowedError');
    cerrada = false;
  }

  @override
  Widget vista() => const SizedBox.expand();

  @override
  Future<Uint8List?> foto({required int ladoMaximo}) async =>
      Uint8List.fromList(fotoDePrueba);

  @override
  Future<bool> reanudar() async => true;

  @override
  void cerrar() => cerrada = true;
}

/// El botón redondo de la cámara.
Finder disparador() => find.bySemanticsLabel('Tomar foto');

/// Abre la cámara, toma [cuantas] seguidas y, si [listo], la cierra.
Future<void> tomarSeguidas(
  WidgetTester tester,
  int cuantas, {
  bool listo = true,
}) async {
  CamaraGuiasScreen.crear = CamaraDePrueba.new;
  await tester.tap(find.text('Tomar foto'));
  await tester.pumpAndSettle();
  for (var i = 0; i < cuantas; i++) {
    expect(find.text('Foto ${i + 1}'), findsOneWidget);
    await tester.tap(disparador());
    await tester.pumpAndSettle();
  }
  if (!listo) return;
  await tester.tap(find.text('Listo'));
  await tester.pumpAndSettle();
}
