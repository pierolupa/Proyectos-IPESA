import 'dart:async';
import 'dart:js_interop';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

import '../camara.dart';

Camara crear() => _CamaraWeb();

class _CamaraWeb implements Camara {
  web.MediaStream? _imagen;
  web.HTMLVideoElement? _video;
  bool _cerrada = false;
  final _lienzo = web.HTMLCanvasElement();

  @override
  Future<void> abrir() async {
    _apagar();
    final imagen = await web.window.navigator.mediaDevices
        .getUserMedia(
          web.MediaStreamConstraints(
            audio: false.toJS,
            // Lo que alcanza para leer la guía completa; más solo la haría
            // lenta. 4:3 es la forma de una hoja.
            video:
                {
                      'facingMode': {'ideal': 'environment'},
                      'width': {'ideal': 1920},
                      'height': {'ideal': 1440},
                      // Sin recortarla: que se vea la hoja completa.
                      'resizeMode': {'ideal': 'none'},
                    }.jsify()
                    as JSAny,
          ),
        )
        .toDart;
    _imagen = imagen;
    // Cerraron la pantalla mientras pedía permiso.
    if (_cerrada) return _apagar();
    _mostrar();
  }

  void _mostrar() {
    final video = _video;
    if (video == null) return;
    video.srcObject = _imagen;
    unawaited(video.play().toDart.then((_) {}, onError: (_) {}));
  }

  @override
  Widget vista() => HtmlElementView.fromTagName(
    tagName: 'video',
    onElementCreated: (elemento) {
      final video = elemento as web.HTMLVideoElement;
      video
        ..autoplay = true
        ..muted = true
        // iPhone: si no, la abre a pantalla completa como un video.
        ..setAttribute('playsinline', '')
        ..setAttribute('muted', '');
      video.style
        ..width = '100%'
        ..height = '100%'
        ..objectFit = 'contain'
        ..backgroundColor = '#000'
        // Los toques son de los botones de la app.
        ..pointerEvents = 'none';
      _video = video;
      _mostrar();
    },
  );

  @override
  Future<Uint8List?> foto({required int ladoMaximo}) async {
    final video = _video;
    if (video == null || video.readyState < 2 || video.videoWidth == 0) {
      return null;
    }
    final ancho = video.videoWidth, alto = video.videoHeight;
    final escala = min(1, ladoMaximo / max(ancho, alto));
    _lienzo
      ..width = (ancho * escala).round()
      ..height = (alto * escala).round();
    (_lienzo.getContext('2d')! as web.CanvasRenderingContext2D)
      ..imageSmoothingQuality = 'high'
      ..drawImage(video, 0, 0, _lienzo.width, _lienzo.height);
    final lista = Completer<web.Blob?>();
    _lienzo.toBlob(
      ((web.Blob? b) => lista.complete(b)).toJS,
      'image/jpeg',
      0.85.toJS,
    );
    final archivo = await lista.future;
    if (archivo == null) return null;
    return (await archivo.arrayBuffer().toDart).toDart.asUint8List();
  }

  @override
  Future<bool> reanudar() async {
    final viva =
        _imagen?.getVideoTracks().toDart.any(
          (t) => t.readyState == 'live' && !t.muted,
        ) ??
        false;
    if (viva) _mostrar();
    return viva;
  }

  void _apagar() {
    for (final t in _imagen?.getTracks().toDart ?? <web.MediaStreamTrack>[]) {
      t.stop();
    }
    _imagen = null;
    _video?.srcObject = null;
  }

  @override
  void cerrar() {
    _cerrada = true;
    _apagar();
  }
}
