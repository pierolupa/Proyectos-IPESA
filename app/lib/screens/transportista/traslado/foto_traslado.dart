import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import '../../../models/flete.dart';
import '../../../models/traslado.dart';
import 'piezas.dart';

enum EstadoFoto {
  enCola,
  leyendo,
  leida,

  /// No sirve: hay que tomarla otra vez.
  repetir,

  /// Falló la IA o la conexión, no la foto: se vuelve a leer la misma.
  fallo,
}

/// Una foto de la pantalla de captura y lo que se leyó de ella.
class FotoTraslado {
  FotoTraslado(this.bytes);

  final id = codigoUnico();
  Uint8List bytes;
  String escaneo = codigoUnico();
  EstadoFoto estado = EstadoFoto.enCola;
  LecturaTraslado lectura = const LecturaTraslado();

  /// Por qué hay que repetirla o reintentar.
  String titulo = '';
  String mensaje = '';

  final bultos = TextEditingController();
  final peso = TextEditingController();
  final volumen = TextEditingController();

  /// La ruta que se eligió a mano para esta guía.
  RutaElegida? ruta;

  /// Lo que respondió el servidor si no se pudo despachar.
  String? error;

  bool get leyendose =>
      estado == EstadoFoto.enCola || estado == EstadoFoto.leyendo;
  bool get leida => estado == EstadoFoto.leida;

  /// Leída, pero sin bultos o peso (el volumen es opcional).
  String? get falta =>
      leida ? faltaMedidas(bultos.text, peso.text, volumen.text) : null;

  /// Le anotaron la V, pero no se leyó bien y nadie la ha escrito.
  bool get volumenPorVer =>
      leida && lectura.volumenDudoso && volumen.text.trim().isEmpty;

  /// Otra foto en su lugar: se lee desde cero.
  void cambiar(Uint8List otra) {
    bytes = otra;
    escaneo = codigoUnico();
    lectura = const LecturaTraslado();
    bultos.clear();
    peso.clear();
    volumen.clear();
    ruta = null;
    reiniciar();
  }

  void reiniciar() {
    estado = EstadoFoto.enCola;
    titulo = '';
    mensaje = '';
    error = null;
  }

  void dispose() {
    bultos.dispose();
    peso.dispose();
    volumen.dispose();
  }
}
