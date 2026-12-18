import { AbsoluteFill, Easing, interpolate, useCurrentFrame, useVideoConfig } from "remotion";
import { C, F } from "./tema";

// Fondo papel con cuadrícula, como la app.
export const Fondo: React.FC<{ color?: string }> = ({ color = C.papel }) => (
  <AbsoluteFill
    style={{
      backgroundColor: color,
      backgroundImage: "linear-gradient(rgba(15,23,42,0.045) 1px, transparent 1px), linear-gradient(90deg, rgba(15,23,42,0.045) 1px, transparent 1px)",
      backgroundSize: "48px 48px",
    }}
  />
);

// Entrada suave (sube y aparece) con retraso en segundos.
export const Aparece: React.FC<{ delay?: number; children: React.ReactNode; style?: React.CSSProperties; dy?: number }> = ({ delay = 0, children, style, dy = 26 }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  return (
    <div
      style={{
        ...style,
        opacity: interpolate(frame, [delay * fps, delay * fps + 0.5 * fps], [0, 1], { extrapolateLeft: "clamp", extrapolateRight: "clamp" }),
        translate: interpolate(frame, [delay * fps, delay * fps + 0.7 * fps], [`0px ${dy}px`, "0px 0px"], {
          extrapolateLeft: "clamp",
          extrapolateRight: "clamp",
          easing: Easing.bezier(0.16, 1, 0.3, 1),
        }),
      }}
    >
      {children}
    </div>
  );
};

export const Logo: React.FC<{ size?: number }> = ({ size = 46 }) => (
  <div style={{ width: size, height: size, borderRadius: size * 0.26, background: C.marca, display: "grid", placeItems: "center", flex: "none" }}>
    <svg width={size * 0.58} height={size * 0.58} viewBox="0 0 24 24" fill="none" stroke="#fff" strokeWidth={2.25} strokeLinecap="round" strokeLinejoin="round">
      <path d="M18 21V10a1 1 0 0 0-1-1H7a1 1 0 0 0-1 1v11" />
      <path d="M22 19a2 2 0 0 1-1 1.73l-8 4.27a2 2 0 0 1-2 0L3 20.73A2 2 0 0 1 2 19V8.35a2 2 0 0 1 1.26-1.86l8-3.2a2 2 0 0 1 1.48 0l8 3.2A2 2 0 0 1 22 8.35Z" />
      <path d="M6 13h12" />
      <path d="M6 17h12" />
    </svg>
  </div>
);

// Encabezado de cada lámina: marca, título corto y rol.
export const Cabecera: React.FC<{ rol: string }> = ({ rol }) => (
  <div style={{ position: "absolute", left: 64, right: 64, top: 30, display: "flex", alignItems: "center", gap: 16, fontFamily: F.sans }}>
    <Logo size={44} />
    <div style={{ fontSize: 26, fontWeight: 700, color: C.tinta }}>Almacén · Picking</div>
    <div
      style={{
        marginLeft: "auto",
        fontSize: 22,
        fontWeight: 700,
        color: C.rack,
        background: "rgba(31,79,163,0.09)",
        border: "1px solid rgba(31,79,163,0.2)",
        borderRadius: 999,
        padding: "8px 20px",
      }}
    >
      {rol}
    </div>
  </div>
);

export const Kicker: React.FC<{ children: React.ReactNode }> = ({ children }) => (
  <div style={{ fontFamily: F.mono, fontWeight: 600, color: C.marca, fontSize: 28, letterSpacing: "0.12em", textTransform: "uppercase" }}>{children}</div>
);

export const Tarjeta: React.FC<{ icono: string; titulo: string; texto: string; naranja?: boolean; delay: number; grande?: boolean }> = ({
  icono,
  titulo,
  texto,
  naranja,
  delay,
  grande,
}) => (
  <Aparece delay={delay} style={{ height: "100%" }}>
    <div
      style={{
        height: "100%",
        background: C.blanco,
        borderRadius: 26,
        padding: grande ? "34px 36px" : "30px 32px",
        border: "1px solid rgba(15,23,42,0.08)",
        boxShadow: "0 2px 0 rgba(0,0,0,0.04), 0 22px 44px -26px rgba(15,23,42,0.35)",
        fontFamily: F.sans,
      }}
    >
      <div style={{ display: "flex", alignItems: "center", gap: 18, marginBottom: 14 }}>
        <div style={{ width: 60, height: 60, borderRadius: 16, background: naranja ? C.marca : C.rack, display: "grid", placeItems: "center", fontSize: 32, flex: "none" }}>
          {icono}
        </div>
        <div style={{ fontSize: grande ? 40 : 36, fontWeight: 700, color: C.tinta }}>{titulo}</div>
      </div>
      <div style={{ fontSize: grande ? 31 : 29, lineHeight: 1.4, color: C.gris }}>{texto}</div>
    </div>
  </Aparece>
);
