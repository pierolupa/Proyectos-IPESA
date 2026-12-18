import React from "react";
import { D, F, ROL, RolId } from "./tema";
import { Aspecto, ELENCO, Persona } from "./Persona";

// Proyección isométrica: u hacia la derecha-abajo, v hacia la izquierda-abajo, z hacia arriba.
const A = 46, B = 26.5, HZ = 50, X0 = 830, Y0 = 150;
export const iso = (u: number, v: number, z = 0) => ({ x: X0 + (u - v) * A, y: Y0 + (u + v) * B - z * HZ });
const pts = (p: [number, number, number][]) => p.map(([u, v, z]) => { const q = iso(u, v, z); return `${q.x.toFixed(1)},${q.y.toFixed(1)}`; }).join(" ");

const Caja: React.FC<{ u: number; v: number; z?: number; w: number; d: number; h: number; top: string; left: string; right: string; stroke?: string; opacity?: number }> = ({ u, v, z = 0, w, d, h, top, left, right, stroke = "none", opacity = 1 }) => (
  <g opacity={opacity} stroke={stroke} strokeWidth={stroke === "none" ? 0 : 1}>
    {/* cara frontal-izquierda (v máx) y frontal-derecha (u máx) */}
    <polygon points={pts([[u, v + d, z], [u + w, v + d, z], [u + w, v + d, z + h], [u, v + d, z + h]])} fill={left} />
    <polygon points={pts([[u + w, v, z], [u + w, v + d, z], [u + w, v + d, z + h], [u + w, v, z + h]])} fill={right} />
    <polygon points={pts([[u, v, z + h], [u + w, v, z + h], [u + w, v + d, z + h], [u, v + d, z + h]])} fill={top} />
  </g>
);

const Piso: React.FC<{ u: number; v: number; w: number; d: number; fill: string; stroke?: string; dash?: string }> = ({ u, v, w, d, fill, stroke, dash }) => (
  <polygon points={pts([[u, v, 0], [u + w, v, 0], [u + w, v + d, 0], [u, v + d, 0]])} fill={fill} stroke={stroke} strokeWidth={stroke ? 2 : 0} strokeDasharray={dash} />
);

const Texto: React.FC<{ u: number; v: number; z?: number; children: React.ReactNode; color?: string; size?: number; mono?: boolean; peso?: number }> = ({ u, v, z = 0, children, color = D.suave, size = 15, mono, peso = 600 }) => {
  const p = iso(u, v, z);
  return (
    <text x={p.x} y={p.y} fill={color} fontSize={size} fontFamily={mono ? F.mono : F.sans} fontWeight={peso} textAnchor="middle" transform={`rotate(0)`}>
      {children}
    </text>
  );
};

// Un rack de 3 niveles a lo largo de u, con vigas naranjas y cajas.
const RACK_V = { "12-01": 1, "12-02": 4.6, "12-03": 8.2 } as const;
const Rack: React.FC<{ nombre: keyof typeof RACK_V }> = ({ nombre }) => {
  const v = RACK_V[nombre], u0 = 8, u1 = 19, d = 1.2;
  const postes = [8, 10.75, 13.5, 16.25, 19];
  const sem = nombre.charCodeAt(4);
  return (
    <g>
      <Piso u={u0} v={v} w={u1 - u0} d={d} fill="rgba(0,0,0,0.25)" />
      {[0.9, 1.8, 2.7].map((z, nivel) => (
        <g key={z}>
          <polygon points={pts([[u0, v, z], [u1, v, z], [u1, v + d, z], [u0, v + d, z]])} fill="rgba(148,163,184,0.10)" />
          {/* cajas en el nivel de abajo de este estante */}
          {Array.from({ length: 9 }).map((_, i) => {
            const on = (i * 7 + nivel * 3 + sem) % 4 !== 0;
            if (!on) return null;
            const uu = u0 + 0.25 + i * 1.2, hh = 0.42 + ((i + nivel + sem) % 3) * 0.1;
            return <Caja key={i} u={uu} v={v + 0.18} z={z - 0.9 + 0.02} w={0.9} d={0.85} h={hh} top="#d8b083" left="#b98a5a" right="#a37548" />;
          })}
        </g>
      ))}
      {postes.map((u) => (
        <g key={u}>
          <Caja u={u - 0.06} v={v} w={0.12} d={0.12} h={2.9} top="#3b6fd8" left="#1f4fa3" right="#16306a" />
          <Caja u={u - 0.06} v={v + d - 0.12} w={0.12} d={0.12} h={2.9} top="#3b6fd8" left="#1f4fa3" right="#16306a" />
        </g>
      ))}
      {[0.9, 1.8, 2.7].map((z) => (
        <polygon key={z} points={pts([[u0, v + d, z - 0.08], [u1, v + d, z - 0.08], [u1, v + d, z], [u0, v + d, z]])} fill={D.marca} />
      ))}
      <Texto u={u1 + 0.9} v={v + d / 2} z={3.1} color="#cbd5e1" size={18} mono>
        {nombre}
      </Texto>
    </g>
  );
};

const Camion: React.FC<{ u: number }> = ({ u }) => (
  <g>
    <Caja u={u} v={15.0} w={4.0} d={1.7} h={1.7} top="#e2e8f0" left="#cbd5e1" right="#94a3b8" />
    <Caja u={u + 4.0} v={15.1} w={1.3} d={1.5} h={1.2} top={D.marca} left="#c2410c" right="#9a3412" />
    <polygon points={pts([[u + 5.3, 15.25, 0.7], [u + 5.3, 16.45, 0.7], [u + 5.3, 16.45, 1.1], [u + 5.3, 15.25, 1.1]])} fill="#0b1734" />
    <Texto u={u + 2.0} v={16.7} z={1.0} color="#334155" size={20} peso={800}>
      TRUJILLO
    </Texto>
  </g>
);

export type EstadoPersona = { id: keyof typeof ELENCO; u: number; v: number; caminando: boolean; paso: number; usando: boolean; mirando: 1 | -1; resalte: number };
export type Aviso = { quien: keyof typeof ELENCO; texto: string; color: string; p: number };
export type Marca = { u: number; v: number; z: number; texto: string; color: string; p: number };

const Etiqueta: React.FC<{ x: number; y: number; nombre: string; rol: RolId; opacity: number }> = ({ x, y, nombre, rol, opacity }) => (
  <g opacity={opacity}>
    <rect x={x - 54} y={y - 14} width={108} height={28} rx={14} fill="rgba(6,13,34,0.82)" stroke={ROL[rol].color} strokeWidth={1.5} />
    <circle cx={x - 38} cy={y} r={5} fill={ROL[rol].color} />
    <text x={x + 6} y={y + 5.5} fill={D.tinta} fontFamily={F.sans} fontWeight={700} fontSize={15} textAnchor="middle">
      {nombre}
    </text>
  </g>
);

const Globo: React.FC<{ x: number; y: number; texto: string; color: string; p: number }> = ({ x, y, texto, color, p }) => {
  if (p <= 0) return null;
  const w = texto.length * 9.6 + 40;
  return (
    <g transform={`translate(${x} ${y}) scale(${0.6 + 0.4 * p})`} opacity={Math.min(1, p * 1.5)}>
      <rect x={-w / 2} y={-46} width={w} height={36} rx={18} fill="#ffffff" />
      <path d="M-8 -11 L0 0 L8 -11 Z" fill="#ffffff" />
      <circle cx={-w / 2 + 19} cy={-28} r={7} fill={color} />
      <text x={-w / 2 + 34} y={-22} fill="#0f172a" fontFamily={F.sans} fontWeight={700} fontSize={16}>
        {texto}
      </text>
    </g>
  );
};

export const PLANO = { iso };

export const Almacen: React.FC<{
  personas: EstadoPersona[];
  avisos?: Aviso[];
  marcas?: Marca[];
  camionU?: number;
  pantallaEduard?: number; // brillo de la laptop (0..1)
  etiquetas?: number;
  zonas?: number; // opacidad de los rótulos de zona
  brillos?: Partial<Record<"oficina" | "racks" | "despacho" | "inventario", number>>;
  extra?: React.ReactNode; // capa encima (fichas que vuelan)
  debajo?: React.ReactNode; // capa sobre el piso (rutas)
}> = ({ personas, avisos = [], marcas = [], camionU = -0.5, pantallaEduard = 0.4, etiquetas = 1, zonas = 1, brillos = {}, extra, debajo }) => {
  const alto = 128;
  // Objetos ordenados por profundidad (v); las personas se intercalan entre los racks.
  const capas: { k: number; el: React.ReactNode }[] = [];
  capas.push({ k: 1.0, el: <Rack key="r1" nombre="12-01" /> });
  capas.push({ k: 4.6, el: <Rack key="r2" nombre="12-02" /> });
  capas.push({ k: 8.2, el: <Rack key="r3" nombre="12-03" /> });
  // Oficina: escritorio y laptop de Eduard.
  capas.push({
    k: 1.6,
    el: (
      <g key="esc">
        <Caja u={1.6} v={1.6} w={2.6} d={1.0} h={0.72} top="#334155" left="#1e293b" right="#0f172a" />
        <Caja u={2.5} v={1.75} w={0.9} d={0.6} h={0.04} z={0.72} top="#cbd5e1" left="#94a3b8" right="#64748b" />
        <polygon points={pts([[2.5, 1.75, 0.76], [3.4, 1.75, 0.76], [3.4, 1.75, 1.32], [2.5, 1.75, 1.32]])} fill={`rgba(96,165,250,${0.35 + pantallaEduard * 0.6})`} stroke="#cbd5e1" strokeWidth={1.5} />
      </g>
    ),
  });
  // Mesa de inventario.
  capas.push({ k: 6.4, el: <Caja key="inv" u={1.4} v={6.4} w={2.2} d={0.9} h={0.72} top="#3b3a5c" left="#2a2946" right="#1f1e36" /> });
  // Pallets en despacho.
  [[1.2, 11.2], [3.0, 11.2], [1.2, 12.6]].forEach(([u, v], i) =>
    capas.push({
      k: v,
      el: (
        <g key={`pal${i}`}>
          <Caja u={u} v={v} w={1.3} d={1.1} h={0.16} top="#a16207" left="#854d0e" right="#713f12" />
          <Caja u={u + 0.1} v={v + 0.1} w={1.1} d={0.9} h={0.55} z={0.16} top="#d8b083" left="#b98a5a" right="#a37548" />
        </g>
      ),
    }),
  );
  capas.push({ k: 15.0, el: <Camion key="cam" u={camionU} /> });
  for (const p of personas) {
    const q = iso(p.u, p.v);
    const a: Aspecto = ELENCO[p.id];
    const w = (alto * 100) / 230;
    capas.push({
      k: p.v + 0.001,
      el: (
        <g key={p.id}>
          {p.resalte > 0 && <ellipse cx={q.x} cy={q.y} rx={46 + 10 * p.resalte} ry={24 + 5 * p.resalte} fill="none" stroke={ROL[a.rol].color} strokeWidth={3} opacity={p.resalte} />}
          <g transform={`translate(${q.x - w / 2} ${q.y - alto + 4})`}>
            <Persona a={a} alto={alto} paso={p.paso} caminando={p.caminando} usando={p.usando} mirando={p.mirando} />
          </g>
        </g>
      ),
    });
  }
  capas.sort((x, y) => x.k - y.k);
  return (
    <svg width={1920} height={1080} viewBox="0 0 1920 1080" style={{ position: "absolute", inset: 0 }}>
      <defs>
        <pattern id="rejilla" width="1" height="1" patternUnits="userSpaceOnUse" />
      </defs>
      {/* losa */}
      <polygon points={pts([[0, 0, 0], [20, 0, 0], [20, 14, 0], [0, 14, 0]])} fill="#0d1a3a" stroke="rgba(148,163,184,0.25)" strokeWidth={2} />
      <polygon points={pts([[0, 14, 0], [20, 14, 0], [20, 14, -0.35], [0, 14, -0.35]])} fill="#081129" />
      <polygon points={pts([[20, 0, 0], [20, 14, 0], [20, 14, -0.35], [20, 0, -0.35]])} fill="#050b1d" />
      {Array.from({ length: 21 }).map((_, i) => (
        <polyline key={`gu${i}`} points={pts([[i, 0, 0], [i, 14, 0]])} stroke="rgba(148,163,184,0.06)" strokeWidth={1} fill="none" />
      ))}
      {Array.from({ length: 15 }).map((_, i) => (
        <polyline key={`gv${i}`} points={pts([[0, i, 0], [20, i, 0]])} stroke="rgba(148,163,184,0.06)" strokeWidth={1} fill="none" />
      ))}
      {/* zonas */}
      <Piso u={0.4} v={0.4} w={5.4} d={4.6} fill="rgba(59,130,246,0.10)" stroke="rgba(96,165,250,0.55)" />
      <Piso u={0.4} v={5.6} w={5.4} d={3.6} fill="rgba(167,139,250,0.10)" stroke="rgba(167,139,250,0.55)" />
      <Piso u={0.4} v={9.9} w={6.4} d={3.8} fill="rgba(245,158,11,0.08)" stroke="rgba(245,158,11,0.6)" dash="10 8" />
      {(brillos.oficina ?? 0) > 0 && <Piso u={0.4} v={0.4} w={5.4} d={4.6} fill={`rgba(59,130,246,${0.28 * (brillos.oficina ?? 0)})`} stroke={`rgba(147,197,253,${brillos.oficina})`} />}
      {(brillos.inventario ?? 0) > 0 && <Piso u={0.4} v={5.6} w={5.4} d={3.6} fill={`rgba(167,139,250,${0.28 * (brillos.inventario ?? 0)})`} stroke={`rgba(196,181,253,${brillos.inventario})`} />}
      {(brillos.despacho ?? 0) > 0 && <Piso u={0.4} v={9.9} w={6.4} d={3.8} fill={`rgba(245,158,11,${0.24 * (brillos.despacho ?? 0)})`} stroke={`rgba(252,211,77,${brillos.despacho})`} />}
      {(brillos.racks ?? 0) > 0 && <Piso u={7.6} v={0.6} w={12} d={9.4} fill={`rgba(59,111,216,${0.22 * (brillos.racks ?? 0)})`} stroke={`rgba(96,165,250,${brillos.racks})`} />}
      {/* pasillos */}
      {[3.2, 6.8, 10.6].map((v) => (
        <polyline key={v} points={pts([[7.6, v, 0], [19.4, v, 0]])} stroke="rgba(250,204,21,0.25)" strokeWidth={2} strokeDasharray="14 10" fill="none" />
      ))}
      <g opacity={zonas}>
        <Texto u={4.6} v={0.8} color="#93c5fd" size={18} peso={800}>OFICINA</Texto>
        <Texto u={4.6} v={6.0} color="#c4b5fd" size={18} peso={800}>INVENTARIO</Texto>
        <Texto u={5.6} v={10.3} color="#fcd34d" size={18} peso={800}>DESPACHO</Texto>
      </g>
      {marcas.map((m, i) => {
        const q = iso(m.u, m.v, 0);
        const t = iso(m.u, m.v, m.z);
        return (
          <g key={i} opacity={m.p}>
            <ellipse cx={q.x} cy={q.y} rx={40 + 14 * m.p} ry={21 + 7 * m.p} fill={`${m.color}33`} stroke={m.color} strokeWidth={2.5} />
            <line x1={q.x} y1={q.y} x2={t.x} y2={t.y + 18} stroke={m.color} strokeWidth={2} strokeDasharray="4 4" />
          </g>
        );
      })}
      {debajo}
      {capas.map((c) => c.el)}
      {marcas.map((m, i) => {
        const t = iso(m.u, m.v, m.z);
        const w = m.texto.length * 10.5 + 28;
        return (
          <g key={`mt${i}`} opacity={m.p}>
            <rect x={t.x - w / 2} y={t.y - 16} width={w} height={32} rx={8} fill={m.color} />
            <text x={t.x} y={t.y + 6} textAnchor="middle" fill="#0b1020" fontFamily={F.mono} fontWeight={600} fontSize={17}>
              {m.texto}
            </text>
          </g>
        );
      })}
      {personas.map((p) => {
        const q = iso(p.u, p.v);
        return <Etiqueta key={`e${p.id}`} x={q.x} y={q.y + 26} nombre={ELENCO[p.id].nombre} rol={ELENCO[p.id].rol} opacity={etiquetas} />;
      })}
      {extra}
      {avisos.map((a, i) => {
        const p = personas.find((x) => x.id === a.quien);
        if (!p) return null;
        const q = iso(p.u, p.v);
        return <Globo key={i} x={q.x} y={q.y - alto - 6} texto={a.texto} color={a.color} p={a.p} />;
      })}
    </svg>
  );
};
