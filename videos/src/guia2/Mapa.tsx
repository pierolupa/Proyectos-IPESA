import { Audio } from "@remotion/media";
import React from "react";
import { AbsoluteFill, Easing, interpolate, Sequence, staticFile, useCurrentFrame } from "remotion";
import { Almacen, Aviso, EstadoPersona, iso, Marca } from "./Almacen";
import { ELENCO } from "./Persona";
import { D, F } from "./tema";
import { FPS } from "./datos";

export type Id = keyof typeof ELENCO;
export type KF = { t: number; u: number; v: number; usando?: boolean };
export type Sonido = "pop" | "alerta" | "exito" | "clic" | "whoosh" | "camion";
export type GuionMapa = {
  personas: Partial<Record<Id, KF[]>>;
  resaltes?: { quien: Id; desde: number; hasta: number }[];
  avisos?: { quien: Id; texto: string; color: string; desde: number; hasta?: number; sonido?: Sonido }[];
  marcas?: { u: number; v: number; z: number; texto: string; color: string; desde: number; hasta?: number; sonido?: Sonido }[];
  fichas?: { de: [number, number, number]; a: [number, number, number]; desde: number; hasta: number; texto: string; color: string; icono?: "excel" | "caja"; sonido?: Sonido }[];
  camara: { t: number; u: number; v: number; zoom: number }[];
  camion?: { t: number; u: number }[];
  pantalla?: { t: number; b: number }[];
  zonas?: { zona: "oficina" | "racks" | "despacho" | "inventario"; desde: number; hasta: number }[];
  etiquetas?: number;
  sonidos?: { t: number; s: Sonido; vol?: number }[];
  rutas?: { puntos: [number, number][]; color: string; desde: number; dur: number; hasta?: number }[];
};

const suave = Easing.inOut(Easing.cubic);
function tramo<T extends { t: number }>(kfs: T[], t: number): [T, T, number] {
  if (t <= kfs[0].t) return [kfs[0], kfs[0], 0];
  for (let i = 0; i < kfs.length - 1; i++) {
    if (t <= kfs[i + 1].t) return [kfs[i], kfs[i + 1], (t - kfs[i].t) / Math.max(1e-6, kfs[i + 1].t - kfs[i].t)];
  }
  const l = kfs[kfs.length - 1];
  return [l, l, 0];
}
const mezcla = (a: number, b: number, p: number) => a + (b - a) * p;

export function estado(id: Id, kfs: KF[], t: number, resalte: number): EstadoPersona {
  const [a, b, p] = tramo(kfs, t);
  const mueve = a !== b && (a.u !== b.u || a.v !== b.v);
  const q = mueve ? Easing.inOut(Easing.quad)(p) : 0;
  const u = mezcla(a.u, b.u, q), v = mezcla(a.v, b.v, q);
  const dx = b.u - b.v - (a.u - a.v);
  // mirando: hacia donde camina; quieto, mantiene la última dirección
  let mirando: 1 | -1 = 1;
  for (let i = 0; i < kfs.length - 1; i++) {
    if (kfs[i].t > t) break;
    const d = kfs[i + 1].u - kfs[i + 1].v - (kfs[i].u - kfs[i].v);
    if (Math.abs(d) > 0.01) mirando = d > 0 ? 1 : -1;
  }
  if (mueve && Math.abs(dx) > 0.01) mirando = dx > 0 ? 1 : -1;
  return { id, u, v, caminando: mueve && p > 0 && p < 1, paso: t * 1.8, usando: !mueve && !!a.usando, mirando, resalte };
}

const pop = (t: number, desde: number, hasta?: number) => {
  const i = interpolate(t, [desde, desde + 0.45], [0, 1], { extrapolateLeft: "clamp", extrapolateRight: "clamp", easing: Easing.out(Easing.back(1.8)) });
  const o = hasta === undefined ? 1 : interpolate(t, [hasta, hasta + 0.35], [1, 0], { extrapolateLeft: "clamp", extrapolateRight: "clamp" });
  return Math.min(i, o);
};

const IconoExcel = () => (
  <g>
    <rect x={-22} y={-28} width={44} height={56} rx={6} fill="#ffffff" />
    <rect x={-22} y={-28} width={44} height={16} rx={6} fill="#16a34a" />
    <text x={0} y={-15} textAnchor="middle" fill="#fff" fontFamily={F.sans} fontWeight={800} fontSize={12}>XLSX</text>
    {[0, 1, 2, 3].map((r) => (
      <rect key={r} x={-14} y={-4 + r * 7} width={28} height={3.5} rx={1.5} fill="#bbf7d0" />
    ))}
  </g>
);

const Ficha: React.FC<{ f: NonNullable<GuionMapa["fichas"]>[number]; t: number }> = ({ f, t }) => {
  if (t < f.desde || t > f.hasta + 0.3) return null;
  const p = Easing.inOut(Easing.cubic)(Math.min(1, Math.max(0, (t - f.desde) / (f.hasta - f.desde))));
  const A = iso(...f.de), Bp = iso(...f.a);
  const x = mezcla(A.x, Bp.x, p);
  const y = mezcla(A.y, Bp.y, p) - Math.sin(p * Math.PI) * 140;
  const o = interpolate(t, [f.desde, f.desde + 0.15, f.hasta, f.hasta + 0.3], [0, 1, 1, 0], { extrapolateLeft: "clamp", extrapolateRight: "clamp" });
  const s = interpolate(t, [f.hasta, f.hasta + 0.3], [1, 0.4], { extrapolateLeft: "clamp", extrapolateRight: "clamp" });
  const w = f.texto.length * 9.5 + 52;
  return (
    <g transform={`translate(${x} ${y}) scale(${s})`} opacity={o}>
      <circle r={70} fill={f.color} opacity={0.12} />
      {f.icono === "excel" ? (
        <IconoExcel />
      ) : (
        <g>
          <rect x={-w / 2} y={-19} width={w} height={38} rx={19} fill={D.noche} stroke={f.color} strokeWidth={2.5} />
          <rect x={-w / 2 + 12} y={-8} width={16} height={16} rx={3} fill={f.color} />
          <text x={-w / 2 + 36} y={6} fill={D.tinta} fontFamily={F.mono} fontWeight={600} fontSize={16}>{f.texto}</text>
        </g>
      )}
    </g>
  );
};

export const EscenaMapa: React.FC<{ g: GuionMapa; inicio?: Partial<Record<Id, [number, number]>> }> = ({ g }) => {
  const frame = useCurrentFrame();
  const t = frame / FPS;
  const ids = Object.keys(g.personas) as Id[];
  const personas = ids.map((id) => {
    const r = (g.resaltes ?? []).filter((x) => x.quien === id).reduce((m, x) => Math.max(m, pop(t, x.desde, x.hasta)), 0);
    return estado(id, g.personas[id]!, t, r);
  });
  const avisos: Aviso[] = (g.avisos ?? []).map((a) => ({ quien: a.quien, texto: a.texto, color: a.color, p: pop(t, a.desde, a.hasta) }));
  const marcas: Marca[] = (g.marcas ?? []).map((m) => ({ u: m.u, v: m.v, z: m.z, texto: m.texto, color: m.color, p: pop(t, m.desde, m.hasta) }));
  const [c0, c1, cp] = tramo(g.camara, t);
  const q = suave(cp);
  const cu = mezcla(c0.u, c1.u, q), cv = mezcla(c0.v, c1.v, q), zoom = mezcla(c0.zoom, c1.zoom, q);
  const P = iso(cu, cv, 0.8);
  let camionU = -0.4;
  if (g.camion) { const [a, b, p] = tramo(g.camion, t); camionU = mezcla(a.u, b.u, Easing.in(Easing.quad)(p)); }
  let pantalla = 0.35;
  if (g.pantalla) { const [a, b, p] = tramo(g.pantalla, t); pantalla = mezcla(a.b, b.b, p); }
  const brillos: Record<string, number> = {};
  for (const z of g.zonas ?? []) brillos[z.zona] = Math.max(brillos[z.zona] ?? 0, Math.min(interpolate(t, [z.desde, z.desde + 0.4], [0, 1], { extrapolateLeft: "clamp", extrapolateRight: "clamp" }), interpolate(t, [z.hasta, z.hasta + 0.5], [1, 0], { extrapolateLeft: "clamp", extrapolateRight: "clamp" })));
  const sonidos: { t: number; s: Sonido; vol?: number }[] = [...(g.sonidos ?? [])];
  for (const a of g.avisos ?? []) sonidos.push({ t: a.desde, s: a.sonido ?? "pop" });
  for (const m of g.marcas ?? []) sonidos.push({ t: m.desde, s: m.sonido ?? "pop" });
  for (const f of g.fichas ?? []) { sonidos.push({ t: f.desde, s: "whoosh", vol: 0.6 }); if (f.sonido) sonidos.push({ t: f.hasta, s: f.sonido }); }
  return (
    <AbsoluteFill style={{ background: `radial-gradient(1400px 800px at 50% 35%, ${D.noche2}, ${D.noche})`, overflow: "hidden" }}>
      <AbsoluteFill style={{ transformOrigin: "0 0", transform: `translate(${960 - P.x * zoom}px, ${590 - P.y * zoom}px) scale(${zoom})` }}>
        <Almacen
          personas={personas}
          avisos={avisos}
          marcas={marcas}
          camionU={camionU}
          pantallaEduard={pantalla}
          brillos={brillos}
          etiquetas={g.etiquetas ?? 1}
          extra={(g.fichas ?? []).map((f, i) => <Ficha key={i} f={f} t={t} />)}
          debajo={(g.rutas ?? []).map((r, i) => {
            const d = r.puntos.map(([u, v], j) => { const q = iso(u, v); return `${j ? "L" : "M"}${q.x.toFixed(1)} ${q.y.toFixed(1)}`; }).join(" ");
            const p = interpolate(t, [r.desde, r.desde + r.dur], [0, 1], { extrapolateLeft: "clamp", extrapolateRight: "clamp", easing: Easing.inOut(Easing.quad) });
            const o = r.hasta === undefined ? 1 : interpolate(t, [r.hasta, r.hasta + 0.5], [1, 0], { extrapolateLeft: "clamp", extrapolateRight: "clamp" });
            if (p <= 0) return null;
            return (
              <g key={i} opacity={o}>
                <path d={d} pathLength={1} fill="none" stroke={r.color} strokeOpacity={0.25} strokeWidth={14} strokeLinecap="round" strokeLinejoin="round" strokeDasharray={`${p} 1`} />
                <path d={d} pathLength={1} fill="none" stroke={r.color} strokeWidth={3.5} strokeLinecap="round" strokeLinejoin="round" strokeDasharray={`${p} 1`} />
              </g>
            );
          })}
        />
      </AbsoluteFill>
      {sonidos.map((s, i) => (
        <Sequence key={i} from={Math.max(0, Math.round(s.t * FPS))} name={`Sonido · ${s.s}`} layout="none">
          <Audio src={staticFile(`sonido/${s.s}.mp3`)} volume={s.vol ?? 0.55} />
        </Sequence>
      ))}
    </AbsoluteFill>
  );
};
