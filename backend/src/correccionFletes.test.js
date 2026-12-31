const { createHash } = require('crypto');
const { cambiosDeFletes, leerLista } = require('./correccionFletes');

const crudo = 'foto-a||Trujillo|Lima|23;foto-b|60|Chiclayo|Cajamarca|45;DESP-0009||||23';
const lista = leerLista(crudo, createHash('sha256').update(crudo).digest('hex'));
const cabecera = ['Escaneo', 'Volumen (m3)', 'Flete desde', 'Flete hasta', 'Flete (S/)'];
const hoja = (codigo, flete) => [codigo, ...Array(11).fill(''), flete];

it('cambia la ruta y el flete, y el total de la hoja', () => {
  expect(cambiosDeFletes(lista, [cabecera, ['foto-b', '', 'Lima', 'Cajamarca', 60], ['x'], ['foto-a']], [[], hoja('DESP-0009', '')])).toEqual([
    { range: 'Traslados!V4:X4', values: [['Trujillo', 'Lima', 23]] },
    { range: 'Traslados!V2:X2', values: [['Chiclayo', 'Cajamarca', 45]] },
    { range: 'Despachos!M2', values: [[23]] },
  ]);
});

it('no toca lo que ya cambió ni usa otra lista', () => {
  expect(cambiosDeFletes(lista, [cabecera, ['foto-a', '', '', '', 30], ['foto-b', '', '', '', 45]], [hoja('DESP-0009', 23)])).toEqual([]);
  jest.spyOn(console, 'error').mockImplementation(() => {});
  expect(leerLista(crudo)).toEqual([]);
  expect(leerLista('')).toEqual([]);
});
