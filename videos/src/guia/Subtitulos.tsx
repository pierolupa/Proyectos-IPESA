import { useCurrentFrame, useVideoConfig, interpolate } from "remotion";
import type { Caption } from "@remotion/captions";
import { C, F } from "./tema";

// Agrupa las palabras en frases (cada oración es una página).
const paginar = (caps: Caption[]) => {
  const pags: Caption[][] = [[]];
  for (const c of caps) {
    pags[pags.length - 1].push(c);
    if (c.pageBreakAfter) pags.push([]);
  }
  return pags.filter((p) => p.length);
};

// Subtítulos de una narración: muestra la oración actual y resalta lo ya dicho.
export const Subtitulos: React.FC<{ captions: Caption[]; ancho?: number }> = ({ captions, ancho = 1500 }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const ms = (frame / fps) * 1000;
  const pags = paginar(captions);
  const i = pags.findIndex((p, n) => ms >= p[0].startMs - 150 && (n === pags.length - 1 || ms < pags[n + 1][0].startMs - 150));
  if (i < 0) return null;
  const pag = pags[i];
  const fin = pag[pag.length - 1].endMs;
  if (i === pags.length - 1 && ms > fin + 900) return null;
  const aparece = interpolate(ms, [pag[0].startMs - 150, pag[0].startMs + 100], [0, 1], { extrapolateLeft: "clamp", extrapolateRight: "clamp" });
  return (
    <div style={{ position: "absolute", left: 0, right: 0, bottom: 34, display: "flex", justifyContent: "center", pointerEvents: "none" }}>
      <div
        style={{
          maxWidth: ancho,
          background: "rgba(15,23,42,0.86)",
          borderRadius: 18,
          padding: "14px 30px 16px",
          fontFamily: F.sans,
          fontSize: 36,
          lineHeight: 1.32,
          fontWeight: 500,
          textAlign: "center",
          color: "rgba(255,255,255,0.55)",
          opacity: aparece,
          translate: `0px ${(1 - aparece) * 10}px`,
          boxShadow: "0 18px 40px -18px rgba(15,23,42,0.6)",
        }}
      >
        {pag.map((w, n) => (
          <span key={n} style={{ color: ms >= w.startMs ? C.blanco : undefined }}>
            {w.text}
          </span>
        ))}
      </div>
    </div>
  );
};
