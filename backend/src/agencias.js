/**
 * Agencias de transporte y encomiendas que el mapa general muestra como
 * referencia. Están en la pestaña "Agencias" de la base y se editan a mano;
 * el servidor la crea una sola vez con AGENCIAS_INICIALES.
 */
const COLUMNAS_AGENCIA = Object.freeze([
  'Agencia', 'Dirección', 'Distrito', 'Ubicación (Google Maps)', 'Teléfono', 'Destinos',
]);

const texto = (v) => String(v ?? '').replace(/\s+/g, ' ').trim();

/**
 * "-12.0542, -76.9600", tal como lo copia Google Maps; null si no son dos
 * números dentro del Perú (así un error de tipeo no sale en el mar).
 */
function leerUbicacion(valor) {
  const m = /^\(?\s*(-?\d+(?:\.\d+)?)\s*[,;\s]\s*(-?\d+(?:\.\d+)?)\s*\)?$/.exec(texto(valor));
  if (!m) return null;
  const [lat, lng] = [Number(m[1]), Number(m[2])];
  return lat > -18.5 && lat < 0.1 && lng > -81.5 && lng < -68.5 ? { lat, lng } : null;
}

/** Las filas de la pestaña (sin encabezado) → las agencias que se pueden ubicar. */
function leerAgencias(filas) {
  return filas.flatMap(([nombre, direccion, distrito, ubicacion, telefono, destinos]) => {
    const punto = leerUbicacion(ubicacion);
    if (!texto(nombre) || !punto) return [];
    return [{
      nombre: texto(nombre),
      direccion: texto(direccion),
      distrito: texto(distrito),
      telefono: texto(telefono),
      destinos: texto(destinos),
      ...punto,
    }];
  });
}

// Con teléfono y destinos.
const CON_DESTINOS = Object.freeze([
  ['Expreso Los Chankas', 'Av. Los Chancas 541', 'Santa Anita', '-12.0377601, -76.9648047',
    '+51 931 836 096', 'Andahuaylas, Abancay, Ayacucho, Cusco'],
  ['Cruz del Sur', 'Av. Francisco Bolognesi 501', 'Santa Anita', '-12.053823, -76.9704468',
    '+51 1 3115050', 'Red nacional (ciudades por confirmar)'],
  ['Urbano Express', 'Ca. 6 A lote 13', 'Santa Anita', '-12.0398668, -76.9589901',
    '', 'Por confirmar'],
  ['Olva Santa Anita', 'Av. Santa Rosa 131', 'Santa Anita', '-12.052463, -76.9615148',
    '+51 1 7140909', 'Todo el país (25 regiones)'],
  ['Unión Cargo Express (Molina)', 'Av. Nicolás Arriola 2090', 'San Luis', '-12.0733493, -77.0030511',
    '+51 951 551 058', 'Ayacucho'],
  ['Agencia Molina', 'Av. San Luis 700', 'San Luis', '-12.0726038, -77.0029083',
    '+51 951 551 058', 'Ayacucho'],
  ['Chexpress San Luis', 'Av. San Luis 505', 'San Luis', '-12.0700386, -77.003994',
    '+51 954 416 924', 'Cusco, Arequipa, Juliaca (según reseñas, por confirmar)'],
  ['Chavin Express Transport', 'Río Tumbes 242', 'San Luis', '-12.0748045, -77.002663',
    '+51 916 033 757', 'Por confirmar'],
  ['Antezana', 'Av. San Luis 824', 'San Luis', '-12.0736398, -77.0022602',
    '+51 1 7149634', 'Huancayo, Huanta, Ayacucho, Andahuaylas'],
  ['Logistics Cargo Express S.A.', 'Av. México 260', 'La Victoria', '-12.0764155, -77.0268873',
    '+51 1 6737919', 'Por confirmar'],
  ['Transmar Cargo', 'Av. Bausate y Meza 680', 'La Victoria', '-12.0641706, -77.0249976',
    '+51 1 2650190', 'Pucallpa, Tingo María, Huánuco, Tocache, Aucayacu, Chiclayo'],
  ['Andeskar Carga Express', 'Jr. Renovación 300', 'La Victoria', '-12.06357, -77.02697',
    '+51 1 3328113', 'Por confirmar'],
  ['Transportes Shalom', 'Jr. Luna Pizarro 701', 'La Victoria', '-12.067058, -77.0270743',
    '+51 1 7158800', 'Todo el país'],
  ['Orion Express Logistic SAC', 'Av. Bausate y Meza 446', 'La Victoria', '-12.0645675, -77.0282001',
    '+51 974 318 818', 'Por confirmar'],
]);
// La ubicación que tenían en la primera versión de la lista las que ya estaban.
const UBICACION_ANTERIOR = Object.freeze({
  'Cruz del Sur · Santa Anita': '-12.05508, -76.97122',
  'Unión Cargo Express (Molina) · San Luis': '-12.07281, -77.003',
  'Antezana · San Luis': '-12.0735, -77.00233',
  'Transportes Shalom · La Victoria': '-12.06712, -77.02716',
});

/**
 * La primera versión de la pestaña no tenía teléfono ni destinos. Con las
 * filas que hay (sin encabezado), qué filas completar (número de fila → datos)
 * y cuáles agregar. Lo que alguien haya cambiado a mano no se toca.
 */
function completarAgencias(filas) {
  const cambios = [];
  const nuevas = [];
  for (const datos of CON_DESTINOS) {
    const [nombre, direccion, distrito] = datos;
    const anterior = UBICACION_ANTERIOR[`${nombre} · ${distrito}`];
    const i = anterior ? filas.findIndex((f) => texto(f[3]) === anterior) : -1;
    if (i >= 0) cambios.push({ fila: i + 2, datos });
    else if (!filas.some((f) => texto(f[0]) === nombre && texto(f[1]) === direccion)) nuevas.push(datos);
  }
  return { cambios, nuevas };
}

// Locales de La Victoria, San Luis, Ate y Santa Anita. De OpenStreetMap
// (© colaboradores de OpenStreetMap, ODbL) y de reparto.
const AGENCIAS_INICIALES = Object.freeze([
  ...CON_DESTINOS,
  ['Ave Fénix', 'Av. Paseo de la República 749', 'La Victoria', '-12.06608, -77.03286'],
  ['Bahía Continental', 'Jr. Renovación', 'La Victoria', '-12.06307, -77.02694'],
  ['Cavassa', 'Jr. Antonio Raimondi', 'La Victoria', '-12.06094, -77.03396'],
  ['Cavassa', 'Av. José Gálvez', 'La Victoria', '-12.06696, -77.03194'],
  ['Civa', 'Av. Paseo de la República', 'La Victoria', '-12.06339, -77.03347'],
  ['Civa (Excluciva)', 'Av. Javier Prado Este 1155', 'La Victoria', '-12.08935, -77.01576'],
  ['Cromotex', 'Av. Nicolás Arriola 881', 'La Victoria', '-12.08059, -77.01227'],
  ['Cromotex', 'Av. Paseo de la República', 'La Victoria', '-12.06444, -77.0333'],
  ['Cruz del Sur', 'Av. Javier Prado Este 1108', 'La Victoria', '-12.08938, -77.01694'],
  ['Cruz del Sur Cargo', 'Av. Aviación', 'La Victoria', '-12.07012, -77.01219'],
  ['Emtrafesa', 'Av. Paseo de la República 799', 'La Victoria', '-12.06625, -77.03267'],
  ['Estrella Polar', 'Jr. Luna Pizarro 338', 'La Victoria', '-12.06205, -77.02806'],
  ['Etucsa', 'Av. Nicolás Arriola', 'La Victoria', '-12.08498, -77.01494'],
  ['Expreso Dorado', 'Av. 28 de Julio', 'La Victoria', '-12.06388, -77.032'],
  ['Expreso Grael', 'Jr. Prolongación Andahuaylas 699', 'La Victoria', '-12.06661, -77.02567'],
  ['Expreso Lobato', 'Av. 28 de Julio', 'La Victoria', '-12.06175, -77.01982'],
  ['Expreso Los Chankas', 'Jr. Luna Pizarro 459', 'La Victoria', '-12.06382, -77.02767'],
  ['Expreso Molina', 'Av. 28 de Julio 1860', 'La Victoria', '-12.06251, -77.02304'],
  ['Flores', 'Av. Paseo de la República', 'La Victoria', '-12.06458, -77.03321'],
  ['GH Bus', 'Av. Iquitos', 'La Victoria', '-12.07326, -77.02981'],
  ['Ittsa', 'Jr. Humboldt', 'La Victoria', '-12.06651, -77.03229'],
  ['Ittsa Cargo', 'Av. José Gálvez 623', 'La Victoria', '-12.06695, -77.03167'],
  ['Jaksa', 'Av. Iquitos 387', 'La Victoria', '-12.06318, -77.03078'],
  ['Julio César', 'Av. José Gálvez 562', 'La Victoria', '-12.06565, -77.03208'],
  ['La Merced', 'Av. 28 de Julio 1581', 'La Victoria', '-12.06265, -77.02664'],
  ['Libertadores', 'Jr. Luna Pizarro 218', 'La Victoria', '-12.06046, -77.02821'],
  ['Marvisur', 'Jr. Luna Pizarro', 'La Victoria', '-12.06457, -77.02779'],
  ['Megabus', 'Jr. Luna Pizarro 240', 'La Victoria', '-12.06085, -77.0282'],
  ['Moquegua Turismo', 'Av. José Gálvez 599', 'La Victoria', '-12.06623, -77.03181'],
  ['Móvil Bus', 'Av. Nicolás Arriola 780', 'La Victoria', '-12.08214, -77.01305'],
  ['Móvil Bus', 'Av. Paseo de la República 749', 'La Victoria', '-12.06563, -77.03274'],
  ['Oltursa', 'Jr. Manuel Cisneros', 'La Victoria', '-12.06599, -77.02179'],
  ['Palomino', 'Av. Nicolás Arriola', 'La Victoria', '-12.0795, -77.01169'],
  ['Perla del Oriente', 'Av. Nicolás Arriola', 'La Victoria', '-12.08487, -77.01494'],
  ['Perú Bus / Soyuz', 'Av. México 250', 'La Victoria', '-12.07568, -77.02679'],
  ['Perú Bus / Soyuz (carga)', 'Av. México 333', 'La Victoria', '-12.07651, -77.02661'],
  ['Rey Bus', 'Jr. Renovación', 'La Victoria', '-12.06047, -77.02751'],
  ['Shalom', 'Av. México', 'La Victoria', '-12.07338, -77.01756'],
  ['Shalom', 'Av. México 1320', 'La Victoria', '-12.07337, -77.01599'],
  ['Shalom', 'Av. Manco Cápac 205', 'La Victoria', '-12.0606, -77.02967'],
  ['Tarapoto Courier', 'Jr. Luna Pizarro 546', 'La Victoria', '-12.06469, -77.02767'],
  ['Tarapoto Courier', 'Av. José Gálvez', 'La Victoria', '-12.06074, -77.03253'],
  ['Terminal Vía Gol', 'Jr. García Naranjo 570', 'La Victoria', '-12.06153, -77.0268'],
  ['Todo Cargo', 'Jr. Luna Pizarro 592', 'La Victoria', '-12.06538, -77.02771'],
  ['Transmar', 'Jr. Luna Pizarro', 'La Victoria', '-12.06275, -77.02773'],
  ['Transmar Express', 'Av. Nicolás Arriola 197', 'La Victoria', '-12.08866, -77.01732'],
  ['Transportes Línea', 'Jr. Canta', 'La Victoria', '-12.06991, -77.03074'],
  ['Transportes Línea', 'Av. Isabel La Católica', 'La Victoria', '-12.07002, -77.02599'],
  ['Transportes Reyna', 'Jr. Prolongación Andahuaylas', 'La Victoria', '-12.06463, -77.02606'],
  ['Transportes THR', 'Jr. Luna Pizarro 601', 'La Victoria', '-12.06588, -77.02732'],
  ['Transportes Vía', 'Av. Nicolás Arriola 539', 'La Victoria', '-12.0843, -77.0148'],
  ['Turismo Barranca', 'Av. Bausate y Meza', 'La Victoria', '-12.06418, -77.02509'],
  ['Turismo Central', 'Jr. Luna Pizarro 450', 'La Victoria', '-12.06369, -77.0278'],
  ['Turismo Central', 'Av. Nicolás Arriola', 'La Victoria', '-12.08509, -77.01531'],
  ['Turismo Días', 'Av. Bausate y Meza 126', 'La Victoria', '-12.06509, -77.03248'],
  ['Turismo Paramonga', 'Jr. Luna Pizarro 251', 'La Victoria', '-12.06081, -77.02808'],
  ['Turismo Real', 'Av. Bausate y Meza', 'La Victoria', '-12.06512, -77.0317'],
  ['Turismo Sol Peruano', 'Jr. Luna Pizarro 453', 'La Victoria', '-12.06372, -77.02769'],
  ['Turismo Tacna Internacional', 'Av. Paseo de la República', 'La Victoria', '-12.06451, -77.03327'],
  ['Viajes Perú Cargo', 'Jr. Luna Pizarro', 'La Victoria', '-12.0599, -77.02817'],
  ['Yalet Courier', 'Jr. Hipólito Unanue', 'La Victoria', '-12.06729, -77.02846'],
  ['Transportes Balletta', 'Av. Agustín Gamarra', 'San Luis', '-12.0676, -76.9905'],
  ['Terminal Yerbateros', 'Av. Nicolás Ayllón 1352', 'San Luis', '-12.0644, -76.99619'],
  ['Shalom', 'Av. Nicolás Ayllón', 'Ate', '-12.05709, -76.96947'],
  ['Shalom', 'Av. Santa Rosa', 'Ate', '-12.07082, -76.98101'],
  ['Tarapoto Courier', 'Calle Huayllabamba', 'Ate', '-12.05418, -76.96002'],
  ['Terminal a Pasco', 'Av. Marcos Puente Llanos', 'Ate', '-12.03044, -76.92256'],
  ['Terminal Salazar', 'Av. Nicolás Ayllón 1329', 'Ate', '-12.06353, -76.99576'],
  ['Expreso Pérez e Hijos', 'Av. Huarochirí', 'Santa Anita', '-12.04048, -76.95329'],
  ['LBA Cargo', 'Los Robles 201', 'Santa Anita', '-12.04707, -76.97687'],
  ['Shalom', 'Av. Santa Rosa 147', 'Santa Anita', '-12.05234, -76.96158'],
  ['Turismo San Juan', 'Av. Huancaray', 'Santa Anita', '-12.03751, -76.95283'],
  ['Turismo Santa María', 'Av. Huancaray', 'Santa Anita', '-12.03712, -76.95297'],
]);

module.exports = {
  COLUMNAS_AGENCIA, AGENCIAS_INICIALES, completarAgencias, leerAgencias, leerUbicacion,
};
