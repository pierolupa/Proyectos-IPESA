import { Video } from "@remotion/media";
import React from "react";
import { AbsoluteFill, Easing, interpolate, Sequence, staticFile, useCurrentFrame } from "remotion";
import { ClipApp, CLIPS, FPS } from "./datos";
import { ELENCO, Persona } from "./Persona";
import { Entra, Etapa, Hud, Kicker, Noche, Sfx, Vidrio, Voz } from "./piezas";
import { D, F, ROL } from "./tema";

const ETAPA_DE: Record<string, Etapa> = {
  a_lista: "cargar", a_excel: "cargar", a_urg: "asignar", a_asig: "asignar", a_ejec: "asignar",
  p_marca: "picking", p_home: "picking", p_ok: "picking", p_ubic: "picking", p_falta: "picking", p_fin: "picking",
  a_guiado: "guiado", i_rev: "inventario", a_valid: "verificar", v_ver: "verificar",
  a_concl: "concluir", a_linea: "concluir", a_dash: "concluir",
};

type Cam = { t: number; x: number; y: number; z: number };
// Recorrido de cámara dentro de la pantalla, siguiendo lo que se toca.
function camara(c: ClipApp): Cam[] {
  const Z = c.mode === "desk" ? 1.5 : 1;
  const kfs: Cam[] = [{ t: 0, x: 0.5, y: 0.5, z: 1 }];
  const fs = c.focos.filter((f) => f.w < 0.9 && f.h < 0.9);
  let prev: Cam = kfs[0];
  for (let i = 0; i < fs.length; i++) {
    const f = fs[i];
    const x = f.x + f.w / 2, y = f.y + f.h / 2;
    const llega = f.t + 0.35;
    if (prev.z > 1 && llega - prev.t < 1.1 && Math.hypot(x - prev.x, (y - prev.y) * 0.6) < 0.22) continue;
    if (prev.z > 1 && llega - prev.t > 4.2) {
      const fuera = { t: prev.t + 2.2, x: 0.5, y: 0.5, z: 1 };
      kfs.push(fuera);
      prev = fuera;
      if (llega - fuera.t < 1.4) continue;
    }
    const k = { t: Math.max(llega, prev.t + 0.7), x, y, z: Z };
    kfs.push(k);
    prev = k;
  }
  kfs.push({ t: Math.max(prev.t + 1.8, c.duracion - 1.6), x: 0.5, y: 0.5, z: 1 });
  return kfs.map((k) => {
    const m = 0.5 / k.z;
    return { ...k, x: Math.min(1 - m, Math.max(m, k.x)), y: Math.min(1 - m, Math.max(m, k.y)) };
  });
}
function enCamara(kfs: Cam[], t: number): Cam {
  const T = 0.75;
  let cur = kfs[0];
  for (let i = 1; i < kfs.length; i++) {
    const k = kfs[i];
    if (t >= k.t) { cur = k; continue; }
    if (t > k.t - T) {
      const p = Easing.inOut(Easing.cubic)((t - (k.t - T)) / T);
      return { t, x: cur.x + (k.x - cur.x) * p, y: cur.y + (k.y - cur.y) * p, z: cur.z + (k.z - cur.z) * p };
    }
    break;
  }
  return cur;
}

const Pantalla: React.FC<{ c: ClipApp; w: number; h: number; radio: number }> = ({ c, w, h, radio }) => {
  const t = useCurrentFrame() / FPS;
  const cam = enCamara(camara(c), t);
  const tx = (0.5 - cam.x * cam.z) * w, ty = (0.5 - cam.y * cam.z) * h;
  return (
    <div style={{ width: w, height: h, borderRadius: radio, overflow: "hidden", position: "relative", background: "#060d22" }}>
      <div style={{ position: "absolute", left: 0, top: 0, width: w, height: h, transformOrigin: "0 0", transform: `translate(${tx}px, ${ty}px) scale(${cam.z})` }}>
        <Video src={staticFile(c.file)} muted style={{ width: w, height: h, display: "block" }} />
      </div>
    </div>
  );
};

export const EscenaClip: React.FC<{ id: string; quien: keyof typeof ELENCO; hora: string }> = ({ id, quien, hora }) => {
  const frame = useCurrentFrame();
  const t = frame / FPS;
  const c = CLIPS[id];
  const tel = c.mode === "phone";
  const a = ELENCO[quien];
  const col = ROL[a.rol].color;
  const idx = Math.max(0, c.marcas.findIndex((m, i) => t >= m.t - 0.05 && (i === c.marcas.length - 1 || t < c.marcas[i + 1].t - 0.05)));
  const m = c.marcas[idx];
  const entra = interpolate(frame, [0, 0.73 * FPS], [0, 1], { extrapolateLeft: "clamp", extrapolateRight: "clamp", easing: Easing.bezier(0.16, 1, 0.3, 1) });
  const dispositivo = tel ? (
    <div style={{ position: "absolute", left: 430, top: 150, padding: 14, borderRadius: 70, background: "#05070d", boxShadow: `0 50px 120px -30px rgba(0,0,0,0.9), 0 0 0 2px #2a3350, 0 0 90px -20px ${col}55`, scale: String(0.86 + 0.14 * entra), opacity: entra }}>
      <Pantalla c={c} w={Math.round((880 * 780) / 1688)} h={880} radio={56} />
    </div>
  ) : (
    <div style={{ position: "absolute", left: 50, top: 150, width: 1300, borderRadius: 20, overflow: "hidden", background: "#0b1328", boxShadow: `0 50px 120px -30px rgba(0,0,0,0.9), 0 0 0 1px #24304f, 0 0 120px -40px ${col}66`, scale: String(0.9 + 0.1 * entra), opacity: entra }}>
      <div style={{ height: 38, display: "flex", alignItems: "center", gap: 8, padding: "0 16px", background: "#0e1730", borderBottom: "1px solid #1d2846" }}>
        {["#ff5f57", "#febc2e", "#28c840"].map((k) => (
          <div key={k} style={{ width: 12, height: 12, borderRadius: 6, background: k, opacity: 0.85 }} />
        ))}
        <div style={{ marginLeft: 18, background: "#060d22", borderRadius: 8, padding: "4px 16px", fontSize: 15, color: "#8a94ab", fontFamily: F.mono }}>almacen-picking.vercel.app</div>
      </div>
      <Pantalla c={c} w={1300} h={Math.round((1300 * 900) / 1440)} radio={0} />
    </div>
  );
  const panelL = tel ? 1000 : 1390;
  return (
    <AbsoluteFill>
      <Noche luna={false} estrellas={90} />
      <Hud etapa={ETAPA_DE[m.k]} hora={hora} concluido={id === "admin-4" && m.k !== "a_concl"} />
      {tel && (
        <div style={{ position: "absolute", left: 90, top: 300, opacity: entra, translate: `${(1 - entra) * -40}px 0px` }}>
          <div style={{ position: "absolute", left: 30, top: 610, width: 260, height: 50, borderRadius: "50%", background: `radial-gradient(${col}55, transparent 70%)` }} />
          <Persona a={a} alto={640} usando />
        </div>
      )}
      {dispositivo}
      <div style={{ position: "absolute", left: panelL, right: 56, top: 160, bottom: 70, display: "flex", flexDirection: "column", gap: 24, fontFamily: F.sans }}>
        <Entra t={0.2}>
          <div style={{ display: "flex", alignItems: "center", gap: 16 }}>
            {!tel && (
              <div style={{ width: 92, height: 92, borderRadius: 46, overflow: "hidden", background: `${col}33`, border: `2px solid ${col}`, display: "flex", justifyContent: "center", flex: "none" }}>
                <div style={{ marginTop: 6 }}>
                  <Persona a={a} alto={190} />
                </div>
              </div>
            )}
            <div>
              <div style={{ fontSize: 34, fontWeight: 700, color: D.tinta }}>{a.nombre}</div>
              <div style={{ display: "inline-block", marginTop: 4, fontSize: 19, fontWeight: 700, color: "#0b1020", background: col, borderRadius: 999, padding: "4px 14px" }}>{ROL[a.rol].nombre}</div>
            </div>
          </div>
        </Entra>
        {c.marcas.map((mm, i) => (
          <Sequence key={mm.k} from={Math.round(mm.t * FPS)} durationInFrames={Math.max(1, Math.round(((i === c.marcas.length - 1 ? c.duracion : c.marcas[i + 1].t) - mm.t) * FPS))} layout="none" name={`Paso · ${mm.titulo}`}>
            <Entra t={0} dy={26}>
              <Vidrio acento={`${col}88`} style={{ padding: tel ? "36px 40px" : "30px 32px" }}>
                <Kicker color={col}>{c.marcas.length > 1 ? `Paso ${i + 1} de ${c.marcas.length}` : ROL[a.rol].nombre}</Kicker>
                <div style={{ fontFamily: F.serif, fontSize: tel ? 92 : 64, lineHeight: 1.02, margin: "14px 0 18px" }}>{mm.titulo}</div>
                <div style={{ fontSize: tel ? 34 : 28, lineHeight: 1.42, color: D.suave }}>{mm.texto}</div>
              </Vidrio>
            </Entra>
          </Sequence>
        ))}
        {c.marcas.length > 1 && (
          <div style={{ marginTop: "auto", display: "flex", flexDirection: "column", gap: 10 }}>
            {c.marcas.map((mm, i) => (
              <div key={mm.k} style={{ display: "flex", alignItems: "center", gap: 12, fontSize: tel ? 26 : 22, fontWeight: 600, color: i < idx ? "#86efac" : i === idx ? D.tinta : D.tenue }}>
                <div style={{ width: 28, height: 28, borderRadius: 14, display: "grid", placeItems: "center", fontSize: 15, fontWeight: 800, background: i < idx ? "rgba(34,197,94,0.18)" : i === idx ? col : "rgba(255,255,255,0.07)", color: i === idx ? "#0b1020" : undefined }}>
                  {i < idx ? "✓" : i + 1}
                </div>
                {mm.titulo}
              </div>
            ))}
          </div>
        )}
      </div>
      {c.focos.filter((f) => f.tipo === "click").map((f, i) => (
        <Sfx key={i} s="clic" t={f.t} vol={0.35} />
      ))}
      <Sfx s="whoosh" t={0} vol={0.3} />
      {c.marcas.map((mm) => (
        <Voz key={mm.k} k={mm.k} desde={mm.t} />
      ))}
    </AbsoluteFill>
  );
};
