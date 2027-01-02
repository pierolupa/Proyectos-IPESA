import 'dart:convert';

import 'package:intl/intl.dart';

import 'despacho.dart';
import 'traslado.dart';

const _filasMinimas = 25;

/// "200", "0.30", "1158.33".
String _peso(double kg) =>
    kg == kg.roundToDouble() ? '${kg.toInt()}' : kg.toStringAsFixed(2);

String _volumen(double? m3) => m3 == null ? '' : numeroCorto(m3);

const _estilo = '''
*{box-sizing:border-box;margin:0}
@page{size:A4 portrait;margin:12mm}
body{font:12px Arial,Helvetica,sans-serif;color:#000;background:#fff;padding-right:2px}
@media screen{body{width:186mm;margin:12mm auto}}
.e{display:flex;justify-content:space-between;align-items:center;padding-bottom:6px;font-size:16px}
.e h1{font-size:25px;display:inline}
.e h2{font-size:18px;letter-spacing:.3px;display:inline-block;margin-right:12px;vertical-align:middle}
.c{font:bold 17px "Courier New",Courier,monospace;border:2px solid #000;padding:4px 10px;display:inline-block;vertical-align:middle}
table{width:100%;border-collapse:collapse;table-layout:fixed;border:2px solid #000}
.t{margin-top:-2px}
td,th{border:1px solid #000;padding:4px 7px;height:26px}
tr,.fi{break-inside:avoid}
.k,th{background:#eee;text-align:center;font-weight:bold;font-size:12px;-webkit-print-color-adjust:exact;print-color-adjust:exact}
.v{font-weight:bold;font-size:13px}
.t td{height:26px;padding:1px 7px;font-size:11.5px;line-height:1.1}
.t .g{font:bold 12px "Courier New",Courier,monospace}
.t .n{text-align:center}small{display:block;font-size:9px}
.t .to td{font-weight:bold;font-size:12.5px}
.fi{display:flex;border:2px solid #000;margin-top:-2px;text-align:center}
.fi div{flex:1;padding:68px 18px 8px;white-space:nowrap}.fi div+div{border-left:1px solid #000}
.fi b{display:block;border-top:1px solid #000;padding-top:4px;font-size:13px}
''';

/// La hoja de despacho para imprimir (A4 vertical), como la del sistema
/// anterior: la placa, el conductor y las firmas se llenan a mano. Un
/// consolidado es una sola fila, con sus guías juntas. La hora es la de la última
/// guía que entró: si le agregan más, se nota cuál copia es la vigente.
String htmlDeHoja(HojaDespacho hoja) {
  final filas = hoja.filas;
  final e = const HtmlEscape().convert;
  final t = totalesDe(filas);
  // Siempre la hora de Perú, no la del equipo.
  final cuando = hoja.fecha.toUtc().subtract(const Duration(hours: 5));
  final fecha = DateFormat('dd/MM/yyyy').format(cuando);
  final hora = DateFormat('HH:mm').format(cuando);
  final dia = hoja.dia.split('-').reversed.join('/');
  final cuerpo = StringBuffer();
  final vacias = _filasMinimas - filas.length;
  for (final (i, f) in filas.indexed) {
    cuerpo.write(
      '<tr><td class="n">${i + 1}</td>'
      '<td>${f.cliente.isEmpty ? '(sin cliente)' : e(f.cliente)}'
      '${f.distrito.isEmpty ? '' : '<small>${e(f.distrito)}</small>'}</td>'
      '<td class="g">${e(f.texto)}</td>'
      '<td class="n">${f.bultos ?? ''}</td>'
      '<td class="n">${f.peso == null ? '' : _peso(f.peso!)}</td>'
      '<td class="n">${_volumen(f.volumen)}</td></tr>',
    );
  }
  for (var i = 0; i < vacias; i++) {
    cuerpo.write(
      '<tr><td class="n">${filas.length + i + 1}</td>'
      '<td></td><td></td><td></td><td></td><td></td></tr>',
    );
  }
  return '<!DOCTYPE html><html lang="es"><head><meta charset="utf-8">'
      '<title>${e(hoja.codigo)}</title><style>$_estilo</style></head><body>'
      '<div class="e"><div><h1>IPESA</h1> Sucursal ${e(sedeDe(hoja.almacen))}</div>'
      '<div><h2>HOJA DE DESPACHO</h2><span class="c">${e(hoja.codigo)}</span></div></div>'
      '<table><tr><td class="k" style="width:15%">FECHA</td>'
      '<td class="v" style="width:35%">$fecha</td>'
      '<td class="k" style="width:15%">TRANSPORTE</td>'
      '<td class="v">${e(hoja.transporte)}</td></tr>'
      '<tr><td class="k">HORA</td><td class="v">$hora</td>'
      '<td class="k">PLACA</td><td></td></tr>'
      '<tr><td class="k">GUÍAS DEL</td><td class="v">${e(dia)}</td>'
      '<td class="k">CONDUCTOR</td><td></td></tr></table>'
      '<table class="t"><thead><tr><th style="width:6%">N°</th>'
      '<th style="width:36%">CLIENTE</th><th>GUÍA</th>'
      '<th style="width:10%">BULTOS</th><th style="width:10%">PESO</th>'
      '<th style="width:9%">M3</th></tr></thead>'
      '<tbody>$cuerpo'
      '<tr class="to"><td></td><td>TOTAL · ${guiasTexto(t.guias)}</td><td></td>'
      '<td class="n">${t.bultos}</td>'
      '<td class="n">${_peso(t.peso)}</td>'
      '<td class="n">${_volumen(t.volumen)}</td></tr></tbody></table>'
      '<div class="fi"><div><b>FIRMA DESPACHADOR</b>'
      'Nombre: ${e(hoja.almacen)}</div>'
      '<div><b>FIRMA TRANSPORTISTA</b>'
      'Nombre: ____________________ DNI: ____________</div></div>'
      '</body></html>';
}
