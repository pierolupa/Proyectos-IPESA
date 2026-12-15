import { finVoz, pal } from "./datos";
import { GuionMapa, Id, KF } from "./Mapa";
import { ROL } from "./tema";

// Posiciones de base de cada persona en el plano (u, v).
export const BASE: Record<Id, [number, number]> = { eduard: [2.6, 3.4], pancho: [6.8, 3.4], emerson: [3.2, 7.7], victor: [5.0, 12.2] };
const quieto = (id: Id, usando = false, pos = BASE[id]): KF[] => [{ t: 0, u: pos[0], v: pos[1], usando }];
const LAPTOP: [number, number, number] = [2.95, 1.75, 1.3];
const VEL = 3.6; // unidades por segundo al caminar

// Recorre una lista de puntos a velocidad constante; `paradas` = índices donde se detiene `espera` segundos.
export function caminar(desde: number, puntos: [number, number][], paradas: Record<number, number> = {}, usandoAlParar = true): { kfs: KF[]; llegadas: number[]; fin: number } {
  const kfs: KF[] = [{ t: desde, u: puntos[0][0], v: puntos[0][1], usando: false }];
  let t = desde;
  const llegadas: number[] = [desde];
  for (let i = 1; i < puntos.length; i++) {
    const [u0, v0] = puntos[i - 1], [u1, v1] = puntos[i];
    t += Math.hypot(u1 - u0, v1 - v0) / VEL;
    kfs.push({ t, u: u1, v: v1, usando: usandoAlParar });
    llegadas.push(t);
    if (paradas[i]) { t += paradas[i]; kfs.push({ t, u: u1, v: v1, usando: false }); }
  }
  return { kfs, llegadas, fin: t };
}
const antes = (kf: KF[], id: Id, usando = false): KF[] => [{ t: 0, u: BASE[id][0], v: BASE[id][1], usando }, ...kf];

const C = { pick: ROL.pick.color, verif: ROL.verif.color, inv: ROL.inv.color, admin: ROL.admin.color, aviso: "#f59e0b" };

export function beatAlmacen(): GuionMapa {
  const k = "almacen";
  const of = pal(k, "oficina"), ra = pal(k, "racks"), de = pal(k, "despacho"), tr = pal(k, "Trujillo"), fin = finVoz(k);
  return {
    personas: { eduard: quieto("eduard"), pancho: quieto("pancho"), emerson: quieto("emerson", true), victor: quieto("victor") },
    camara: [
      { t: 0, u: 10, v: 7, zoom: 0.86 },
      { t: of, u: 3.2, v: 2.6, zoom: 1.35 },
      { t: ra, u: 13, v: 5, zoom: 1.08 },
      { t: de, u: 3.6, v: 12, zoom: 1.3 },
      { t: tr, u: 8.5, v: 8, zoom: 0.92 },
      { t: fin + 1, u: 8.5, v: 8, zoom: 0.95 },
    ],
    zonas: [
      { zona: "oficina", desde: of - 0.3, hasta: ra - 0.3 },
      { zona: "racks", desde: ra - 0.3, hasta: de - 0.3 },
      { zona: "despacho", desde: de - 0.3, hasta: tr - 0.2 },
    ],
    marcas: [{ u: 2.6, v: 15.9, z: 2.6, texto: "81130102 · TRUJILLO", color: "#ff8a3d", desde: tr - 0.2 }],
  };
}

export function beatCarga(): GuionMapa {
  const k = "s_carga";
  const ex = pal(k, "Excel"), ca = pal(k, "carga"), fin = finVoz(k);
  const ids = ["81130101", "81130102", "81130103"];
  return {
    personas: { eduard: quieto("eduard"), pancho: quieto("pancho", true), emerson: quieto("emerson", true), victor: quieto("victor") },
    resaltes: [{ quien: "eduard", desde: 0.3, hasta: fin + 0.6 }],
    camara: [
      { t: 0, u: 5.5, v: 3, zoom: 1.55 },
      { t: ex + 0.6, u: 3.6, v: 2.3, zoom: 1.9 },
      { t: fin + 0.4, u: 4.4, v: 2.8, zoom: 1.75 },
      { t: fin + 1.6, u: 2.95, v: 1.7, zoom: 3.2 },
    ],
    fichas: [
      { de: [13, -4, 7], a: LAPTOP, desde: ex - 0.5, hasta: ex + 0.7, texto: "", color: "#16a34a", icono: "excel", sonido: "clic" },
      ...ids.map((id, i) => ({ de: LAPTOP, a: [9 + i * 1.5, 3.3 + i * 2.2, 2.2] as [number, number, number], desde: ca + 0.2 + i * 0.25, hasta: ca + 1.3 + i * 0.25, texto: id, color: i === 1 ? "#ff8a3d" : C.admin, sonido: "pop" as const })),
    ],
    pantalla: [{ t: 0, b: 0.3 }, { t: ex + 0.7, b: 0.3 }, { t: ex + 1.0, b: 1 }],
    avisos: [{ quien: "eduard", texto: "5 tareas nuevas", color: C.admin, desde: ca + 1.6 }],
    etiquetas: 1,
  };
}

// Ruta de picking: dos paradas en el pasillo 1 (racks 12-01 y 12-02) y la tercera en el pasillo 2 (rack 12-03).
export const RUTA_PANCHO: [number, number][] = [[6.8, 3.4], [10, 3.3], [13.5, 3.3], [19.6, 3.3], [19.6, 6.8], [16, 6.8]];
export function beatPicking(): GuionMapa & { fin: number } {
  const k = "s_picking";
  const ce = pal(k, "celular"), j2 = pal(k, "Pancho", 2), p1 = pal(k, "primera"), p2 = pal(k, "segunda"), p3 = pal(k, "tercera"), dos = pal(k, "dos");
  const w = caminar(j2, RUTA_PANCHO, { 1: 0.9, 2: 0.9 });
  const [a1, a2, a3] = [w.llegadas[1], w.llegadas[2], w.llegadas[5]];
  const fin = Math.max(finVoz(k), a3 + 1.4);
  return {
    fin,
    personas: { eduard: quieto("eduard"), pancho: antes(w.kfs, "pancho", true), emerson: quieto("emerson", true), victor: quieto("victor") },
    resaltes: [{ quien: "pancho", desde: ce, hasta: fin + 1 }],
    fichas: [{ de: LAPTOP, a: [6.8, 3.4, 2.6], desde: ce - 0.9, hasta: ce + 0.1, texto: "81130102", color: C.pick }],
    avisos: [{ quien: "pancho", texto: "Pedido urgente", color: C.pick, desde: ce + 0.1, hasta: j2 - 0.1 }],
    rutas: [{ puntos: RUTA_PANCHO, color: C.pick, desde: j2 - 0.6, dur: 1.4 }],
    marcas: [
      { u: 10, v: 2.4, z: 3.1, texto: "1 · 12-01-03-001", color: "#e2e8f0", desde: p1, hasta: a1 },
      { u: 13.5, v: 4.6, z: 3.1, texto: "2 · 12-02-03-002", color: "#e2e8f0", desde: p2, hasta: a2 },
      { u: 16, v: 8.2, z: 3.1, texto: "3 · 12-03-03-003", color: "#e2e8f0", desde: p3, hasta: a3 },
      { u: 10, v: 2.4, z: 3.1, texto: "MG-0910 · 1/1", color: "#4ade80", desde: a1, sonido: "exito" },
      { u: 13.5, v: 4.6, z: 3.1, texto: "AT-208113 · 6/6", color: "#4ade80", desde: a2, sonido: "exito" },
      { u: 16, v: 8.2, z: 3.1, texto: "KJ-3029 · 2/3", color: "#fb923c", desde: Math.max(a3, dos), sonido: "alerta" },
    ],
    camara: [
      { t: 0, u: 5.5, v: 3.2, zoom: 1.45 },
      { t: j2, u: 9.5, v: 4, zoom: 1.2 },
      { t: a2, u: 13, v: 4.2, zoom: 1.35 },
      { t: a3, u: 16, v: 6.6, zoom: 1.5 },
      { t: fin + 0.4, u: 16, v: 6.8, zoom: 1.65 },
      { t: fin + 1.4, u: 16, v: 6.8, zoom: 3.0 },
    ],
  };
}

const PANCHO_FIN: [number, number] = [16, 6.8];
const PANCHO_DESP: [number, number] = [6.4, 11.0];
export function beatGuiado(): GuionMapa & { fin: number } {
  const k = "s_guiado";
  const of = pal(k, "oficina"), gu = pal(k, "guiado"), ro = pal(k, "Emerson"), fin = finVoz(k);
  const w = caminar(0.4, [PANCHO_FIN, [7.3, 6.8], [7.3, 10.6], PANCHO_DESP], {}, false);
  return {
    fin,
    personas: { eduard: quieto("eduard"), pancho: w.kfs, emerson: quieto("emerson", true), victor: quieto("victor") },
    resaltes: [{ quien: "eduard", desde: gu - 0.2, hasta: ro - 0.2 }, { quien: "emerson", desde: ro, hasta: fin + 1 }],
    fichas: [{ de: [16, 6.8, 2.6], a: LAPTOP, desde: of - 1.0, hasta: of + 0.1, texto: "81130102 ⚠", color: "#fb923c", sonido: "alerta" }],
    avisos: [
      { quien: "eduard", texto: "Guiado · 1 faltante", color: "#fb923c", desde: gu },
      { quien: "emerson", texto: "Revisar KJ-3029", color: C.inv, desde: ro + 0.2 },
    ],
    zonas: [{ zona: "oficina", desde: of, hasta: ro }, { zona: "inventario", desde: ro, hasta: fin + 2 }],
    camara: [
      { t: 0, u: 11, v: 6.5, zoom: 1.0 },
      { t: of, u: 5, v: 4.5, zoom: 1.2 },
      { t: ro, u: 3.6, v: 6, zoom: 1.4 },
      { t: fin + 1, u: 3.6, v: 6.5, zoom: 1.5 },
    ],
  };
}

const EMERSON_DEST: [number, number] = [13, 10.6];
export function beatInventario(): GuionMapa & { fin: number } {
  const k = "s_inventario";
  const en = pal(k, "encuentra"), fin0 = finVoz(k);
  const w = caminar(0.5, [BASE.emerson, [7.0, 10.6], EMERSON_DEST]);
  const llega = w.llegadas[2];
  const hallazgo = Math.max(llega + 0.3, en);
  const fin = Math.max(fin0, hallazgo + 1.6);
  return {
    fin,
    personas: { eduard: quieto("eduard"), pancho: quieto("pancho", false, PANCHO_DESP), emerson: w.kfs, victor: quieto("victor") },
    resaltes: [{ quien: "emerson", desde: 0, hasta: fin + 1 }],
    marcas: [{ u: 13, v: 9.4, z: 3.8, texto: "12-03-04-003 · +1", color: "#4ade80", desde: hallazgo, sonido: "exito" }],
    camara: [
      { t: 0, u: 4, v: 8, zoom: 1.45 },
      { t: llega, u: 11, v: 10, zoom: 1.5 },
      { t: hallazgo + 0.6, u: 12.6, v: 10, zoom: 1.75 },
      { t: fin + 1.4, u: 13, v: 10.6, zoom: 3.0 },
    ],
  };
}

const VICTOR_PALLET: [number, number] = [3.8, 12.9];
export function beatVerifica(): GuionMapa & { fin: number } {
  const k = "s_verifica";
  const ce = pal(k, "celular"), de = pal(k, "despacho"), fin0 = finVoz(k);
  const w = caminar(ce + 0.4, [BASE.victor, VICTOR_PALLET]);
  const emersonVuelve = caminar(0.2, [EMERSON_DEST, [7.0, 10.6], BASE.emerson], {}, false);
  const fin = Math.max(fin0, w.fin + 1.2);
  return {
    fin,
    personas: { eduard: quieto("eduard"), pancho: quieto("pancho", false, PANCHO_DESP), emerson: emersonVuelve.kfs, victor: [...quieto("victor", true), ...w.kfs] },
    resaltes: [{ quien: "victor", desde: ce - 0.3, hasta: fin + 1 }],
    fichas: [{ de: LAPTOP, a: [5.0, 12.2, 2.6], desde: ce - 1.0, hasta: ce, texto: "81130102", color: C.verif, sonido: "pop" }],
    avisos: [{ quien: "victor", texto: "Verificar 81130102", color: C.verif, desde: ce + 0.1, hasta: w.fin - 0.2 }],
    marcas: [{ u: 3.6, v: 11.7, z: 1.9, texto: "81130102", color: "#ff8a3d", desde: de }],
    zonas: [{ zona: "despacho", desde: de - 0.2, hasta: fin + 2 }],
    camara: [
      { t: 0, u: 5, v: 8, zoom: 1.1 },
      { t: ce, u: 4.5, v: 11.5, zoom: 1.6 },
      { t: fin + 0.2, u: 4, v: 12.3, zoom: 1.8 },
      { t: fin + 1.4, u: 3.8, v: 12.9, zoom: 3.0 },
    ],
  };
}

export function beatDespacho(): GuionMapa & { fin: number } {
  const k = "s_despacho";
  const co = pal(k, "concluye"), sa = pal(k, "sale"), fin0 = finVoz(k);
  const fin = Math.max(fin0, sa + 3.2);
  return {
    fin,
    personas: { eduard: quieto("eduard"), pancho: quieto("pancho", false, PANCHO_DESP), emerson: quieto("emerson", true), victor: quieto("victor", false, VICTOR_PALLET) },
    avisos: [
      { quien: "victor", texto: "3 de 3 coinciden", color: C.verif, desde: 0.3, sonido: "exito" },
      { quien: "eduard", texto: "Pedido concluido", color: C.admin, desde: co, sonido: "exito" },
    ],
    camion: [{ t: 0, u: -0.4 }, { t: sa, u: -0.4 }, { t: sa + 3.2, u: -16 }],
    sonidos: [{ t: sa, s: "camion", vol: 0.5 }],
    camara: [
      { t: 0, u: 4.5, v: 10, zoom: 1.35 },
      { t: co, u: 4, v: 6.5, zoom: 1.15 },
      { t: sa, u: 2.5, v: 12, zoom: 1.25 },
      { t: fin + 1, u: 0, v: 13.5, zoom: 1.05 },
    ],
  };
}
