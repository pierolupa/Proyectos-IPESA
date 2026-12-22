const { createHash } = require('crypto');
const { corregirPedidos, leerLista } = require('./correccionPedidos');

const fila = (guia, pedido, entrega) => {
  const f = Array(14).fill('');
  f[0] = guia; f[12] = pedido; f[13] = entrega;
  return f;
};
const LISTA = 'T1|E1|malo|0180000001 T2|E2|malo|0180000002';
const huella = createHash('sha256').update(LISTA).digest('hex');

it('corrige solo las filas que siguen iguales, y una sola vez', () => {
  const lista = leerLista(LISTA, huella);
  const filas = [fila('T1', 'malo', 'E1'), fila('T1', 'otro', 'E1'), fila('T2', 'malo', 'E9'),
    fila('T3', 'malo', 'E1'), fila('T2', 'malo', 'E2'), []];
  expect(corregirPedidos(filas, lista)).toEqual([0, 4]);
  expect(filas.map((f) => f[12])).toEqual(['0180000001', 'otro', 'malo', 'malo', '0180000002', undefined]);
  expect(corregirPedidos(filas, lista)).toEqual([]);
});

it('sin lista, o con una lista distinta de la revisada, no corrige', () => {
  expect(leerLista(undefined).size).toBe(0);
  jest.spyOn(console, 'error').mockImplementation(() => {});
  expect(leerLista(LISTA.replace('0180000001', '0180000007'), huella).size).toBe(0);
  console.error.mockRestore();
});
