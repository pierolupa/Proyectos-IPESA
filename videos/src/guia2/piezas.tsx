import { Audio } from "@remotion/media";
import React from "react";
import { AbsoluteFill, Easing, interpolate, random, Sequence, staticFile, useCurrentFrame, useVideoConfig } from "remotion";
import { FPS, INI } from "./datos";
import { D, F } from "./tema";

// Cielo nocturno del login: degradado, estrellas que titilan y luna.
export const Noche: React.FC<{ luna?: boolean; estrellas?: number }> = ({ luna = true, estrellas = 140 }) => {
  const frame = useCurrentFrame();
  return (
    <AbsoluteFill style={{ background: `radial-gradient(1500px 900px at 70% 10%, #13265a, ${D.noche} 60%), ${D.noche}` }}>
      {Array.from({ length: estrellas }).map((_, i) => {
        const x = random(`x${i}`) * 1920, y = random(`y${i}`) * 900, r = 0.6 + random(`r${i}`) * 1.6;
        const tw = 0.35 + 0.65 * (0.5 + 0.5 * Math.sin((frame * 30) / FPS / (14 + random(`t${i}`) * 30) + i));
        return <div key={i} style={{ position: "absolute", left: x, top: y, width: r * 2, height: r * 2, borderRadius: r, background: "#fff", opacity: tw * 0.8 }} />;
      })}
      {luna && (
        <div style={{ position: "absolute", right: 170, top: 90, width: 96, height: 96, borderRadius: 48, background: "radial-gradient(circle at 40% 40%, #fff9e6, #f3e3b3)", boxShadow: "0 0 80px 30px rgba(255,240,200,0.18)" }} />
      )}
    </AbsoluteFill>
  );
};

export const Entra: React.FC<{ t: number; children: React.ReactNode; dy?: number; style?: React.CSSProperties; dur?: number }> = ({ t, children, dy = 30, style, dur = 0.7 }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const p = interpolate(frame, [t * fps, (t + dur) * fps], [0, 1], { extrapolateLeft: "clamp", extrapolateRight: "clamp", easing: Easing.bezier(0.16, 1, 0.3, 1) });
  return <div style={{ ...style, opacity: p, translate: `0px ${(1 - p) * dy}px`, filter: `blur(${(1 - p) * 8}px)` }}>{children}</div>;
};

export const Logo: React.FC<{ size?: number }> = ({ size = 46 }) => (
  <div style={{ width: size, height: size, borderRadius: size * 0.28, background: D.marca, display: "grid", placeItems: "center", flex: "none", boxShadow: "0 8px 30px -8px rgba(232,89,12,0.7)" }}>
    <svg width={size * 0.58} height={size * 0.58} viewBox="0 0 24 24" fill="none" stroke="#fff" strokeWidth={2.25} strokeLinecap="round" strokeLinejoin="round">
      <path d="M18 21V10a1 1 0 0 0-1-1H7a1 1 0 0 0-1 1v11" />
      <path d="M22 19a2 2 0 0 1-1 1.73l-8 4.27a2 2 0 0 1-2 0L3 20.73A2 2 0 0 1 2 19V8.35a2 2 0 0 1 1.26-1.86l8-3.2a2 2 0 0 1 1.48 0l8 3.2A2 2 0 0 1 22 8.35Z" />
      <path d="M6 13h12" />
      <path d="M6 17h12" />
    </svg>
  </div>
);

export const Kicker: React.FC<{ children: React.ReactNode; color?: string }> = ({ children, color = D.marcaClaro }) => (
  <div style={{ fontFamily: F.mono, fontWeight: 600, color, fontSize: 24, letterSpacing: "0.16em", textTransform: "uppercase" }}>{children}</div>
);

export const Vidrio: React.FC<{ children: React.ReactNode; style?: React.CSSProperties; acento?: string }> = ({ children, style, acento }) => (
  <div
    style={{
      background: "linear-gradient(180deg, rgba(255,255,255,0.09), rgba(255,255,255,0.035))",
      border: `1px solid ${acento ?? D.vidrioBorde}`,
      borderRadius: 28,
      boxShadow: "0 30px 80px -30px rgba(0,0,0,0.7), inset 0 1px 0 rgba(255,255,255,0.08)",
      backdropFilter: "blur(14px)",
      fontFamily: F.sans,
      color: D.tinta,
      ...style,
    }}
  >
    {children}
  </div>
);

// Voz de una escena (empieza en INI segundos).
export const Voz: React.FC<{ k: string; desde?: number }> = ({ k, desde = INI }) => (
  <Sequence name={`Voz · ${k}`} from={Math.round(desde * FPS)} layout="none">
    <Audio src={staticFile(`voz/${k}.mp3`)} />
  </Sequence>
);

export const Sfx: React.FC<{ s: string; t: number; vol?: number }> = ({ s, t, vol = 0.5 }) => (
  <Sequence name={`Sonido · ${s}`} from={Math.max(0, Math.round(t * FPS))} layout="none">
    <Audio src={staticFile(`sonido/${s}.mp3`)} volume={vol} />
  </Sequence>
);

// Barra superior de la simulación: pedido, etapas y hora.
export const ETAPAS = [
  { k: "cargar", t: "Cargar" },
  { k: "asignar", t: "Asignar" },
  { k: "picking", t: "Picking" },
  { k: "guiado", t: "Guiado" },
  { k: "inventario", t: "Inventario" },
  { k: "verificar", t: "Verificación" },
  { k: "concluir", t: "Concluir" },
] as const;
export type Etapa = (typeof ETAPAS)[number]["k"];

export const Hud: React.FC<{ etapa: Etapa; hora: string; concluido?: boolean }> = ({ etapa, hora, concluido }) => {
  const actual = ETAPAS.findIndex((e) => e.k === etapa);
  return (
    <>
    <div style={{ position: "absolute", left: 0, right: 0, top: 0, height: 170, background: "linear-gradient(180deg, rgba(6,13,34,0.92), rgba(6,13,34,0.6) 55%, rgba(6,13,34,0))", zIndex: 9 }} />
    <div style={{ position: "absolute", left: 40, right: 40, top: 26, height: 64, display: "flex", alignItems: "center", gap: 18, fontFamily: F.sans, zIndex: 10 }}>
      <Logo size={46} />
      <div style={{ color: D.tinta, fontWeight: 700, fontSize: 24 }}>Almacén · Picking</div>
      <div style={{ marginLeft: 22, display: "flex", alignItems: "center", gap: 10, padding: "8px 18px", borderRadius: 999, background: "rgba(255,138,61,0.14)", border: "1px solid rgba(255,138,61,0.5)" }}>
        <span style={{ fontFamily: F.mono, fontWeight: 600, color: "#ffd0ad", fontSize: 21 }}>81130102</span>
        <span style={{ color: D.suave, fontSize: 19, fontWeight: 600 }}>Trujillo · Urgente</span>
      </div>
      <div style={{ marginLeft: "auto", display: "flex", alignItems: "center", gap: 6, padding: 6, borderRadius: 999, background: "rgba(255,255,255,0.06)", border: `1px solid ${D.linea}` }}>
        {ETAPAS.map((e, i) => {
          const hecho = i < actual || (concluido && i === actual);
          const on = i === actual && !concluido;
          return (
            <div key={e.k} style={{ fontSize: 18, fontWeight: 700, padding: "8px 15px", borderRadius: 999, color: on ? "#0b1020" : hecho ? "#86efac" : D.tenue, background: on ? "#ffffff" : hecho ? "rgba(34,197,94,0.12)" : "transparent" }}>
              {hecho ? "✓ " : ""}
              {e.t}
            </div>
          );
        })}
      </div>
      <div style={{ fontFamily: F.mono, fontWeight: 600, fontSize: 24, color: D.tinta, padding: "8px 16px", borderRadius: 14, background: "rgba(255,255,255,0.06)", border: `1px solid ${D.linea}` }}>{hora}</div>
    </div>
    </>
  );
};
