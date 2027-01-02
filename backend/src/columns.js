/**
 * Estructura de la hoja "Guias" en Google Sheets (ver ARCHITECTURE.md,
 * sección 3). Fila 1 = encabezados; los datos empiezan en la fila 2.
 * El orden de este arreglo es el orden real de las columnas A..AK.
 * geo_lat/geo_lng = ubicación del último evento mientras está abierta (al
 * registrarla, dónde se recogió); al entregarla no se toca, así el mapa
 * del admin muestra dónde se recogió. cierre_* = dónde y cuándo el
 * transportista la cerró (entregado/finalizado).
 * foto_entrega_url = dónde quedó la foto de la entrega en Vercel Blob
 * (privada; se ve con GET /guias/:numeroGuia/foto, ver fotos.js).
 * motivo_rechazo = por qué el transportista rechazó la tarea (estado
 * "rechazado", POST /guias/:numeroGuia/rechazo).
 * eliminacion = el transportista pidió borrar la tarea ('pendiente') y
 * espera que el administrador lo apruebe; 'rechazada' si el administrador
 * no lo aprobó. motivo_eliminacion = por qué lo pidió.
 * transbordo_estado = el transportista pasó la tarea a otro: 'pendiente'
 * (espera que transbordo_a acepte), 'rechazado' (transbordo_a no aceptó;
 * la tarea sigue con quien la envió) o 'aceptado' (transbordo_de la envió
 * y ahora la tiene el transportista actual).
 * despacho_corte = código del Despacho Corte (ej. DC-261001-1542-K7) si la
 * guía salió en uno: todas las de un mismo corte salen juntas y llegan
 * juntas (POST /despachos-corte y /despachos-corte/:id/llegada).
 * agencia_razon_social, agencia_ruc, agencia_monto = el comprobante que da
 * la agencia de transporte (boleta, factura o vale de encomienda) cuando
 * viene pegado en la foto de la guía: quién lo emitió, su RUC y el total
 * pagado; agencia_comprobante es su número (ej. F017-0034441), para no
 * sumar dos veces el monto si el mismo comprobante está en varias guías.
 * La IA los lee aunque la entrega no esté marcada como agencia.
 * custodia_desde = cuándo el transportista dejó la guía en custodia: se
 * queda con la mercadería y la entrega directo al día siguiente. La guía
 * sigue "en ruta"; al entregarla queda el dato como historia.
 * doc_cliente = la foto del documento que algunos clientes dan al recibir
 * (MIGO de Mota-Engil, H.E.S de SK Rental; ver documentoCliente.js):
 * dónde quedó la foto, o 'correo' si no lo dieron en físico y lo envían
 * por correo al asesor.
 * observacion_entrega = lo que el transportista anotó al entregar, si hubo
 * algo que comentar (opcional). En Rastrear sale "Entregado con
 * observación".
 * recepcion_fecha, recepcion_hora, recepcion_por = qué día (22/12/2026), a
 * qué hora (14:35, de Perú) y qué almacén (su usuario) recibió la guía
 * (opcional e informativo: no cambia el estado ni guarda foto, ver
 * recepcion.js). Solo en la hoja van separadas: en el resto del servidor y
 * en la app, recepcion_fecha es el momento completo (ISO), ver
 * sheetsRepository.js.
 * transporte_carga = el almacén la despachó con un transporte de carga: su
 * nombre. La guía queda "finalizado", pero no se entregó a un cliente (ver
 * transporteCarga.js).
 * agencia_paga = quién paga el envío por agencia, según lo que respondió el
 * transportista al entregar: 'Emisor' (quien envía) o 'Receptor' (quien
 * recibe); vacía si no se preguntó.
 */
const COLUMNS = [
  'numero_guia',
  'estado',
  'tipo_entrega',
  'origen',
  'destino',
  'transportista',
  'destinatario',
  'geo_lat',
  'geo_lng',
  'corregido_por_admin',
  'fecha_creacion',
  'fecha_actualizacion',
  'numero_pedido',
  'numero_entrega',
  'cierre_lat',
  'cierre_lng',
  'fecha_cierre',
  'foto_entrega_url',
  'motivo_rechazo',
  'eliminacion',
  'motivo_eliminacion',
  'transbordo_estado',
  'transbordo_a',
  'transbordo_de',
  'despacho_corte',
  'agencia_razon_social',
  'agencia_ruc',
  'agencia_monto',
  'agencia_comprobante',
  'custodia_desde',
  'doc_cliente',
  'observacion_entrega',
  'recepcion_fecha',
  'recepcion_por',
  'recepcion_hora',
  'transporte_carga',
  'agencia_paga',
];

// Antes se llamaban IPESA y Cliente: así los manda una app sin actualizar.
const PAGADORES_AGENCIA = {
  emisor: 'Emisor', receptor: 'Receptor', ipesa: 'Emisor', cliente: 'Receptor',
};

/** Quién paga el envío por agencia (columna agencia_paga); '' si no es ninguno. */
const pagadorAgencia = (valor) =>
  PAGADORES_AGENCIA[String(valor ?? '').trim().toLowerCase()] || '';

// Solo las escribe la recepción (repo.anotarRecepcion): las demás rutas no
// las tocan, para no borrar una recepción que se anotó mientras tanto.
const COLUMNS_RECEPCION = COLUMNS.filter((c) => c.startsWith('recepcion_'));

const ELIMINACION = Object.freeze({
  PENDIENTE: 'pendiente',
  RECHAZADA: 'rechazada',
});

const TRANSBORDO = Object.freeze({
  PENDIENTE: 'pendiente',
  RECHAZADO: 'rechazado',
  ACEPTADO: 'aceptado',
});

/** "A" para 1, "Z" para 26, "AA" para 27... */
function letraColumna(numero) {
  let n = numero;
  let letras = '';
  while (n > 0) {
    const resto = (n - 1) % 26;
    letras = String.fromCharCode(65 + resto) + letras;
    n = Math.floor((n - 1) / 26);
  }
  return letras;
}

const SHEET_NAME = 'Guias';
const DATA_RANGE = `${SHEET_NAME}!A2:${letraColumna(COLUMNS.length)}`;
const HEADER_RANGE = `${SHEET_NAME}!A1:${letraColumna(COLUMNS.length)}1`;

const ESTADOS = Object.freeze({
  EN_RUTA: 'en_ruta',
  EN_PROCESO_TRASBORDO: 'en_proceso_trasbordo',
  RECEPCION_SUCURSAL: 'recepcion_sucursal',
  ENTREGADO: 'entregado',
  FINALIZADO: 'finalizado',
  // El transportista no pudo o no quiso hacer la tarea (con motivo).
  RECHAZADO: 'rechazado',
});

// Entregada (cliente final o agencia). Rechazada NO cuenta como entregada.
const ESTADOS_FINALES = new Set([ESTADOS.ENTREGADO, ESTADOS.FINALIZADO]);
// Ya no está activa: entregada o rechazada. Su número de guía se puede
// volver a registrar.
const ESTADOS_CERRADOS = new Set([...ESTADOS_FINALES, ESTADOS.RECHAZADO]);

const TIPOS_ENTREGA = Object.freeze({
  CLIENTE_FINAL: 'cliente_final',
  AGENCIA: 'agencia',
  ENTRE_SUCURSALES: 'entre_sucursales',
});

/**
 * Estructura de la hoja "Usuarios" (login simple, ver README.md — NO es
 * un mecanismo de autenticación seguro: el PIN se guarda como texto
 * plano en la hoja. Sirve solo para pruebas internas del equipo.
 */
// provincia y encargado (E, F): de los transportistas. "encargado" es el
// nombre del sub administrador que los supervisa.
const USUARIOS_COLUMNS = ['nombre', 'rol', 'pin', 'activo', 'provincia', 'encargado'];
const USUARIOS_SHEET_NAME = 'Usuarios';
const USUARIOS_DATA_RANGE = `${USUARIOS_SHEET_NAME}!A2:${String.fromCharCode(
  64 + USUARIOS_COLUMNS.length,
)}`;

/**
 * Hoja "Sucursales": el perímetro (círculo) de cada sucursal, que el
 * administrador marca en el mapa. La recepción de un traslado entre
 * sucursales solo se acepta con el GPS dentro de ese círculo.
 */
const SUCURSALES_COLUMNS = ['nombre', 'lat', 'lng', 'radio_m'];
const SUCURSALES_SHEET_NAME = 'Sucursales';
const SUCURSALES_DATA_RANGE = `${SUCURSALES_SHEET_NAME}!A2:${String.fromCharCode(
  64 + SUCURSALES_COLUMNS.length,
)}`;

/**
 * Hoja "Comunicados": los avisos (imágenes) que el administrador publica
 * para el equipo comercial en Rastrear guía. Puede haber varios o ninguno;
 * "hasta" (YYYY-MM-DD, opcional) es el último día en que se muestra.
 */
const COMUNICADOS_COLUMNS = ['id', 'imagen_url', 'publicado_por', 'fecha_publicacion', 'hasta'];
const COMUNICADOS_SHEET_NAME = 'Comunicados';
const COMUNICADOS_DATA_RANGE = `${COMUNICADOS_SHEET_NAME}!A2:${String.fromCharCode(
  64 + COMUNICADOS_COLUMNS.length,
)}`;

const ROLES = Object.freeze({
  TRANSPORTISTA: 'transportista',
  ADMINISTRADOR: 'administrador',
  // Equipo comercial: rastrea todas las guías (solo lectura). Se da de
  // alta a mano en la hoja "Usuarios", igual que los administradores.
  COMERCIAL: 'comercial',
  // Como el administrador, pero solo con las guías de sus transportistas
  // (los que lo tienen en la columna "encargado"). En la hoja puede
  // escribirse "Sub administrador".
  SUB_ADMINISTRADOR: 'sub_administrador',
});

// En la hoja "Usuarios" el rol puede ser "Almacenero": es un transportista
// que además puede recepcionar guías (ver rowToUsuario y recepcion.js).
const ROL_ALMACENERO = 'almacenero';

module.exports = {
  COLUMNS,
  pagadorAgencia,
  COLUMNS_RECEPCION,
  letraColumna,
  SHEET_NAME,
  DATA_RANGE,
  HEADER_RANGE,
  ESTADOS,
  ESTADOS_FINALES,
  ESTADOS_CERRADOS,
  ELIMINACION,
  TIPOS_ENTREGA,
  USUARIOS_COLUMNS,
  USUARIOS_SHEET_NAME,
  USUARIOS_DATA_RANGE,
  SUCURSALES_COLUMNS,
  SUCURSALES_SHEET_NAME,
  SUCURSALES_DATA_RANGE,
  COMUNICADOS_COLUMNS,
  COMUNICADOS_SHEET_NAME,
  COMUNICADOS_DATA_RANGE,
  ROLES,
  ROL_ALMACENERO,
  TRANSBORDO,
};
