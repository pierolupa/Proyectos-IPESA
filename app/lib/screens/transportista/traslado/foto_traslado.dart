import 'dart:typed_data';

import 'package:flutter/widgets.dart';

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

  /// Lo que respondió el servidor si no se pudo despachar.
  String? error;

  bool get leyendose =>
      estado == EstadoFoto.enCola || estado == EstadoFoto.leyendo;
  bool get leida => estado == EstadoFoto.leida;

  /// Leída, pero sin bultos o peso.
  String? get falta => leida ? faltaMedidas(bultos.text, peso.text) : null;

  /// Otra foto en su lugar: se lee desde cero.
  void cambiar(Uint8List otra) {
    bytes = otra;
    escaneo = codigoUnico();
    lectura = const LecturaTraslado();
    bultos.clear();
    peso.clear();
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
  }
}
