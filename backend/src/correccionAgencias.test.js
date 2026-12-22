const { createHash } = require('crypto');
const { COLUMNS } = require('./columns');
const { corregirAgencias, leerLista } = require('./correccionAgencias');

const fila = (datos, largo = COLUMNS.length) => {
  const f = Array(largo).fill('');
  const todo = { estado: 'entregado', tipo_entrega: 'cliente_final', ...datos };
  for (const [k, v] of Object.entries(todo)) f[COLUMNS.indexOf(k)] = v;
  return f;
};
const LISTA = 'AGENCIA UNO S.A.C.|20100000001=T1|aaaaaaa|F1-1|15 T2|bbbbbbb|F1-2|;OTRA|=T3|ccccccc||10.50';
const huella = createHash('sha256').update(LISTA).digest('hex');
const ver = (f) => ['estado', 'tipo_entrega', 'agencia_razon_social', 'agencia_ruc', 'agencia_monto', 'agencia_comprobante']
  .map((c) => f[COLUMNS.indexOf(c)]);

it('las columnas que escribe juntas están juntas en la hoja', () => {
  const i = COLUMNS.indexOf('agencia_razon_social');
  expect(COLUMNS.slice(i, i + 4)).toEqual(
    ['agencia_razon_social', 'agencia_ruc', 'agencia_monto', 'agencia_comprobante']);
  expect(COLUMNS.indexOf('tipo_entrega')).toBe(COLUMNS.indexOf('estado') + 1);
});

it('pasa a agencia solo las filas que siguen iguales, y una sola vez', () => {
  const lista = leerLista(LISTA, huella);
  const filas = [
    fila({ numero_guia: 'T1', foto_entrega_url: 'drive:xxaaaaaaa' }),
    fila({ numero_guia: 'T1', foto_entrega_url: 'drive:xxzzzzzzz' }),
    fila({ numero_guia: 'T2', foto_entrega_url: 'drive:xxbbbbbbb', estado: 'rechazado' }),
    fila({ numero_guia: 'T3', foto_entrega_url: 'drive:xxccccccc' }, 19),
    fila({ numero_guia: 'T2', foto_entrega_url: 'drive:xxbbbbbbb', agencia_razon_social: 'YA' }),
    [],
  ];
  const antes = JSON.stringify([filas[1], filas[2], filas[4], filas[5]]);
  const cambios = corregirAgencias(filas, lista);
  expect(cambios.map((c) => c.fila)).toEqual([0, 0, 3, 3]);
  expect(ver(filas[0])).toEqual(['finalizado', 'agencia', 'AGENCIA UNO S.A.C.', '20100000001', '15', 'F1-1']);
  expect(ver(filas[3])).toEqual(['finalizado', 'agencia', 'OTRA', '', '10.50', '']);
  expect(JSON.stringify([filas[1], filas[2], filas[4], filas[5]])).toBe(antes);
  expect(corregirAgencias(filas, lista)).toEqual([]);
});

it('sin lista, o con una lista distinta de la revisada, no corrige', () => {
  expect(leerLista(undefined).size).toBe(0);
  jest.spyOn(console, 'error').mockImplementation(() => {});
  expect(leerLista(LISTA.replace('F1-1', 'F1-9'), huella).size).toBe(0);
  console.error.mockRestore();
});
