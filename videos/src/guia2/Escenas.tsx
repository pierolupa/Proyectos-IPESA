import React from "react";
import { AbsoluteFill, Easing, interpolate, useCurrentFrame } from "remotion";
import { Almacen } from "./Almacen";
import { FPS, pal } from "./datos";
import { BASE } from "./beats";
import { ELENCO, Persona } from "./Persona";
import { Entra, Kicker, Logo, Noche, Sfx, Vidrio, Voz } from "./piezas";
import { D, F, ROL } from "./tema";

const useT = () => useCurrentFrame() / FPS;
const clamp = { extrapolateLeft: "clamp", extrapolateRight: "clamp" } as const;

// ------------------------------------------------------------------ Portada
export const Intro: React.FC = () => {
  const t = useT();
  const k = "intro";
  const per = pal(k, "personas");
  const z = interpolate(t, [0, 16], [0.62, 0.7], clamp);
  const ids = Object.keys(BASE) as (keyof typeof BASE)[];
  return (
    <AbsoluteFill>
      <Noche />
      <AbsoluteFill style={{ transformOrigin: "0 0", transform: `translate(${700}px, ${330 - (z - 0.62) * 300}px) scale(${z})`, opacity: interpolate(t, [0.3, 1.6], [0, 1], clamp) }}>
        <Almacen
          personas={ids.map((id) => ({ id, u: BASE[id][0], v: BASE[id][1], caminando: false, paso: 0, usando: id !== "eduard", mirando: 1, resalte: interpolate(t, [per, per + 0.5], [0, 1], clamp) }))}
          etiquetas={interpolate(t, [per, per + 0.5], [0, 1], clamp)}
          zonas={0.7}
          pantallaEduard={0.9}
        />
      </AbsoluteFill>
      <AbsoluteFill style={{ background: "linear-gradient(90deg, rgba(6,13,34,0.95) 0%, rgba(6,13,34,0.75) 38%, rgba(6,13,34,0) 62%)" }} />
      <div style={{ position: "absolute", left: 120, top: 250, width: 900 }}>
        <Entra t={0.2}>
          <div style={{ display: "flex", alignItems: "center", gap: 18 }}>
            <Logo size={64} />
            <Kicker>Guía de uso · Simulación</Kicker>
          </div>
        </Entra>
        <Entra t={0.5}>
          <div style={{ fontFamily: F.serif, fontSize: 168, lineHeight: 0.95, color: D.tinta, margin: "34px 0 26px" }}>
            Almacén
            <br />
            Picking
          </div>
        </Entra>
        <Entra t={1.1}>
          <div style={{ fontFamily: F.serif, fontSize: 64, color: "#ffd0ad", fontStyle: "italic" }}>Cada entrega, bajo control.</div>
        </Entra>
        <Entra t={1.6}>
          <div style={{ marginTop: 34, display: "flex", gap: 12 }}>
            {(["admin", "pick", "verif", "inv"] as const).map((r) => (
              <div key={r} style={{ fontFamily: F.sans, fontWeight: 700, fontSize: 22, color: D.tinta, padding: "10px 20px", borderRadius: 999, border: `1px solid ${ROL[r].color}`, background: `${ROL[r].color}22` }}>
                {ROL[r].nombre}
              </div>
            ))}
          </div>
        </Entra>
      </div>
      <Sfx s="whoosh" t={0.3} vol={0.4} />
      <Voz k={k} />
    </AbsoluteFill>
  );
};

// ------------------------------------------------------------------ Por qué importa
const FilaLista: React.FC<{ y: number; urg?: boolean; txt: string; fecha: string }> = ({ y, urg, txt, fecha }) => (
  <div style={{ position: "absolute", left: 0, right: 0, top: y, height: 36, borderRadius: 10, display: "flex", alignItems: "center", gap: 12, padding: "0 14px", background: urg ? "rgba(232,89,12,0.18)" : "rgba(255,255,255,0.05)", border: `1px solid ${urg ? "rgba(255,138,61,0.6)" : D.linea}` }}>
    <span style={{ fontFamily: F.mono, fontSize: 17, color: D.suave }}>{fecha}</span>
    <span style={{ fontFamily: F.mono, fontSize: 18, color: D.tinta, fontWeight: 600 }}>{txt}</span>
    {urg && <span style={{ marginLeft: "auto", fontSize: 15, fontWeight: 800, color: "#ffd0ad" }}>URGENTE</span>}
  </div>
);
export const PorQue: React.FC = () => {
  const t = useT();
  const k = "porque";
  const [re, dv, fl, or, dob, est, reg] = [pal(k, "reclamos"), pal(k, "devoluciones"), pal(k, "fletes"), pal(k, "orden"), pal(k, "doble"), pal(k, "estado"), pal(k, "registrado")];
  const ESTADOS = ["Libre", "Asignada", "En picking", "Guiado", "En validación", "Concluida"];
  const paso = Math.floor((t - est - 0.2) / 0.38);
  const sube = interpolate(t, [or + 0.6, or + 1.5], [0, 1], { ...clamp, easing: Easing.inOut(Easing.cubic) });
  const pick = interpolate(t, [dob + 0.5, dob + 1.1], [0, 1], clamp), verif = interpolate(t, [dob + 1.6, dob + 2.2], [0, 1], clamp);
  const hitos = ["08:00 Carga", "08:20 Picking", "09:40 Verificación", "10:20 Concluido"];
  return (
    <AbsoluteFill>
      <Noche luna={false} />
      <div style={{ position: "absolute", left: 120, top: 150, width: 620 }}>
        <Entra t={0.2}>
          <Kicker>Por qué importa</Kicker>
          <div style={{ fontFamily: F.serif, fontSize: 112, lineHeight: 1, color: D.tinta, margin: "24px 0 40px" }}>Cada error de despacho cuesta.</div>
        </Entra>
        <div style={{ display: "flex", flexDirection: "column", gap: 16 }}>
          {[["Reclamos", re], ["Devoluciones", dv], ["Fletes repetidos", fl]].map(([txt, tt]) => (
            <Entra key={txt as string} t={(tt as number) - 0.1} dy={16} dur={0.5}>
              <div style={{ display: "inline-flex", alignItems: "center", gap: 14, fontFamily: F.sans, fontSize: 36, fontWeight: 600, color: "#fca5a5" }}>
                <span style={{ width: 34, height: 34, borderRadius: 17, display: "grid", placeItems: "center", background: "rgba(239,68,68,0.18)", fontSize: 22 }}>✕</span>
                {txt}
              </div>
            </Entra>
          ))}
        </div>
      </div>
      <div style={{ position: "absolute", left: 820, right: 90, top: 96, display: "flex", flexDirection: "column", gap: 18 }}>
        <Entra t={or - 0.2}>
          <Vidrio style={{ padding: "20px 30px", display: "flex", gap: 30, alignItems: "center" }}>
            <div style={{ width: 290 }}>
              <div style={{ fontSize: 36, fontWeight: 700 }}>Orden</div>
              <div style={{ fontSize: 23, color: D.suave, marginTop: 6, lineHeight: 1.3 }}>Primero lo urgente, luego lo más antiguo.</div>
            </div>
            <div style={{ position: "relative", flex: 1, height: 3 * 42 + 36 }}>
              <FilaLista y={0 + sube * 42} txt="81130016" fecha="12/12" />
              <FilaLista y={42 + sube * 42} txt="81130008" fecha="12/12" />
              <FilaLista y={84 + sube * 42} txt="81130011" fecha="13/12" />
              <FilaLista y={126 - sube * 126} urg={sube > 0.02} txt="81130102" fecha="15/12" />
            </div>
          </Vidrio>
        </Entra>
        <Entra t={dob - 0.2}>
          <Vidrio style={{ padding: "20px 30px", display: "flex", gap: 30, alignItems: "center" }}>
            <div style={{ width: 290 }}>
              <div style={{ fontSize: 36, fontWeight: 700 }}>Doble control</div>
              <div style={{ fontSize: 23, color: D.suave, marginTop: 6, lineHeight: 1.3 }}>Se pickea y luego se verifica.</div>
            </div>
            <div style={{ flex: 1, display: "flex", alignItems: "center", gap: 0 }}>
              {[["Pickeado", ROL.pick.color, pick], ["Verificado", ROL.verif.color, verif]].map(([n, c, p], i) => (
                <React.Fragment key={n as string}>
                  {i === 1 && <div style={{ flex: 1, height: 4, borderRadius: 2, background: `linear-gradient(90deg, ${ROL.pick.color} ${verif * 100}%, rgba(255,255,255,0.1) ${verif * 100}%)` }} />}
                  <div style={{ textAlign: "center" }}>
                    <div style={{ width: 70, height: 70, borderRadius: 35, margin: "0 auto", display: "grid", placeItems: "center", fontSize: 42, color: "#0b1020", background: (p as number) > 0.5 ? (c as string) : "rgba(255,255,255,0.08)", scale: String(0.8 + 0.2 * (p as number)) }}>
                      {(p as number) > 0.5 ? "✓" : ""}
                    </div>
                    <div style={{ marginTop: 10, fontSize: 22, fontWeight: 700, color: D.suave }}>{n as string}</div>
                  </div>
                </React.Fragment>
              ))}
            </div>
          </Vidrio>
        </Entra>
        <Entra t={est - 0.3}>
          <Vidrio style={{ padding: "20px 30px", display: "flex", gap: 30, alignItems: "center" }}>
            <div style={{ width: 290 }}>
              <div style={{ fontSize: 36, fontWeight: 700 }}>Estado en tiempo real</div>
              <div style={{ fontSize: 23, color: D.suave, marginTop: 6, lineHeight: 1.3 }}>Sabes en qué paso va cada pedido.</div>
            </div>
            <div style={{ flex: 1, display: "flex", flexWrap: "wrap", gap: 10 }}>
              {ESTADOS.map((e, i) => {
                const hecho = i < paso, on = i === Math.min(paso, ESTADOS.length - 1) && paso >= 0;
                return (
                  <div key={e} style={{ fontSize: 20, fontWeight: 700, padding: "9px 16px", borderRadius: 999, color: on ? "#0b1020" : hecho ? "#86efac" : D.tenue, background: on ? "#ffffff" : hecho ? "rgba(34,197,94,0.14)" : "rgba(255,255,255,0.05)", border: `1px solid ${on ? "#ffffff" : D.linea}` }}>
                    {hecho && !on ? "✓ " : ""}
                    {e}
                  </div>
                );
              })}
            </div>
          </Vidrio>
        </Entra>
        <Entra t={reg - 0.3}>
          <Vidrio style={{ padding: "20px 30px", display: "flex", gap: 30, alignItems: "center" }}>
            <div style={{ width: 290 }}>
              <div style={{ fontSize: 36, fontWeight: 700 }}>Trazabilidad</div>
              <div style={{ fontSize: 23, color: D.suave, marginTop: 6, lineHeight: 1.3 }}>Quién hizo cada paso, y cuándo.</div>
            </div>
            <div style={{ flex: 1, display: "flex", justifyContent: "space-between", position: "relative" }}>
              <div style={{ position: "absolute", left: 12, right: 12, top: 12, height: 3, background: "rgba(255,255,255,0.12)" }} />
              {hitos.map((h, i) => {
                const on = t > reg + 0.2 + i * 0.35;
                return (
                  <div key={h} style={{ position: "relative", textAlign: "center", width: 120 }}>
                    <div style={{ width: 26, height: 26, borderRadius: 13, margin: "0 auto", background: on ? D.marcaClaro : "#1e2a4a", boxShadow: on ? "0 0 18px rgba(255,138,61,0.7)" : "none" }} />
                    <div style={{ marginTop: 12, fontFamily: F.mono, fontSize: 16, color: on ? D.tinta : D.tenue, lineHeight: 1.3 }}>{h.replace(" ", "\n")}</div>
                  </div>
                );
              })}
            </div>
          </Vidrio>
        </Entra>
      </div>
      <Sfx s="pop" t={or} vol={0.35} />
      <Sfx s="exito" t={dob + 1.6} vol={0.35} />
      <Sfx s="pop" t={est} vol={0.35} />
      <Sfx s="pop" t={reg} vol={0.35} />
      <Voz k={k} />
    </AbsoluteFill>
  );
};

// ------------------------------------------------------------------ El equipo
const FUNC: Record<string, [string, string]> = {
  eduard: ["Computadora", "Carga los pedidos y decide quién hace qué."],
  pancho: ["Celular", "Recorre los pasillos y saca los materiales."],
  victor: ["Celular", "Vuelve a contar lo que se pickeó."],
  emerson: ["Tablet", "Busca los materiales que faltaron."],
};
export const Equipo: React.FC = () => {
  const t = useT();
  const k = "equipo";
  const orden = ["eduard", "pancho", "victor", "emerson"] as const;
  const tiempos = { eduard: pal(k, "Eduard"), pancho: pal(k, "Pancho"), victor: pal(k, "Victor"), emerson: pal(k, "Emerson") };
  const activo = [...orden].reverse().find((id) => t >= tiempos[id] - 0.2);
  return (
    <AbsoluteFill>
      <Noche luna={false} />
      <div style={{ position: "absolute", left: 0, right: 0, top: 90, textAlign: "center" }}>
        <Entra t={0.1}>
          <Kicker>El equipo</Kicker>
          <div style={{ fontFamily: F.serif, fontSize: 92, color: D.tinta, marginTop: 14 }}>Cuatro personas, una sola app</div>
        </Entra>
      </div>
      <div style={{ position: "absolute", left: 90, right: 90, top: 330, bottom: 70, display: "grid", gridTemplateColumns: "repeat(4, 1fr)", gap: 30 }}>
        {orden.map((id) => {
          const a = ELENCO[id];
          const c = ROL[a.rol].color;
          const on = activo === id;
          const p = interpolate(t, [tiempos[id] - 0.3, tiempos[id] + 0.4], [0, 1], { ...clamp, easing: Easing.out(Easing.back(1.4)) });
          const bob = Math.sin(t * 2 + id.length) * 3;
          return (
            <div key={id} style={{ opacity: Math.min(1, p * 1.4) * (on || !activo ? 1 : 0.55), scale: String(0.9 + 0.1 * p), transition: "none" }}>
              <Vidrio acento={on ? c : undefined} style={{ height: "100%", padding: "26px 26px 30px", textAlign: "center", position: "relative", overflow: "hidden" }}>
                <div style={{ position: "absolute", left: "50%", top: 300, width: 260, height: 60, marginLeft: -130, borderRadius: "50%", background: `radial-gradient(${c}66, transparent 70%)` }} />
                <div style={{ display: "flex", justifyContent: "center", translate: `0px ${bob}px` }}>
                  <Persona a={a} alto={330} usando={id !== "eduard"} />
                </div>
                <div style={{ fontFamily: F.serif, fontSize: 64, marginTop: 10 }}>{a.nombre}</div>
                <div style={{ display: "inline-block", marginTop: 6, fontSize: 22, fontWeight: 700, color: "#0b1020", background: c, borderRadius: 999, padding: "6px 18px" }}>{ROL[a.rol].nombre}</div>
                <div style={{ marginTop: 16, fontSize: 20, fontWeight: 700, color: D.suave, letterSpacing: "0.08em", textTransform: "uppercase" }}>{FUNC[id][0]}</div>
                <div style={{ marginTop: 8, fontSize: 25, color: D.tinta, lineHeight: 1.35 }}>{FUNC[id][1]}</div>
              </Vidrio>
            </div>
          );
        })}
      </div>
      {orden.map((id) => (
        <Sfx key={id} s="pop" t={tiempos[id] - 0.2} vol={0.35} />
      ))}
      <Voz k={k} />
    </AbsoluteFill>
  );
};

// ------------------------------------------------------------------ Cierre
export const Cierre: React.FC = () => {
  const t = useT();
  const k = "cierre";
  const reglas: [string, string, number][] = [
    ["Atiende primero lo urgente y lo más antiguo", "⏱", pal(k, "atiende")],
    ["Registra la ubicación real", "📍", pal(k, "registra")],
    ["No escondas los faltantes", "⚠", pal(k, "escondas")],
    ["Finaliza cada tarea al terminar", "✓", pal(k, "finaliza")],
  ];
  const gr = pal(k, "Gracias");
  const final = interpolate(t, [gr - 1.2, gr - 0.4], [0, 1], clamp);
  const ids = ["eduard", "pancho", "victor", "emerson"] as const;
  return (
    <AbsoluteFill>
      <Noche />
      <AbsoluteFill style={{ opacity: 1 - final }}>
        <div style={{ position: "absolute", left: 120, top: 150 }}>
          <Entra t={0.1}>
            <Kicker>Cuatro reglas</Kicker>
            <div style={{ fontFamily: F.serif, fontSize: 104, color: D.tinta, marginTop: 16 }}>Para que todo funcione</div>
          </Entra>
        </div>
        <div style={{ position: "absolute", left: 120, right: 120, top: 400, display: "grid", gridTemplateColumns: "1fr 1fr", gap: 26 }}>
          {reglas.map(([txt, ic, tt], i) => (
            <Entra key={txt} t={tt - 0.15} dy={24}>
              <Vidrio style={{ padding: "30px 34px", display: "flex", alignItems: "center", gap: 26 }}>
                <div style={{ width: 76, height: 76, borderRadius: 22, background: D.marca, display: "grid", placeItems: "center", fontSize: 36, flex: "none" }}>{ic}</div>
                <div>
                  <div style={{ fontFamily: F.mono, color: D.marcaClaro, fontSize: 20, fontWeight: 600 }}>0{i + 1}</div>
                  <div style={{ fontSize: 38, fontWeight: 700, marginTop: 4 }}>{txt}</div>
                </div>
              </Vidrio>
            </Entra>
          ))}
        </div>
      </AbsoluteFill>
      <AbsoluteFill style={{ opacity: final, alignItems: "center", justifyContent: "center", textAlign: "center" }}>
        <div style={{ display: "flex", gap: 40, justifyContent: "center", marginBottom: 30 }}>
          {ids.map((id) => (
            <Persona key={id} a={ELENCO[id]} alto={220} usando={id !== "eduard"} />
          ))}
        </div>
        <div style={{ display: "flex", alignItems: "center", gap: 20, justifyContent: "center" }}>
          <Logo size={72} />
          <div style={{ fontFamily: F.serif, fontSize: 120, color: D.tinta }}>Almacén · Picking</div>
        </div>
        <div style={{ fontFamily: F.serif, fontStyle: "italic", fontSize: 54, color: "#ffd0ad", marginTop: 14 }}>Cada entrega, bajo control.</div>
      </AbsoluteFill>
      {reglas.map(([txt, , tt]) => (
        <Sfx key={txt} s="pop" t={tt - 0.15} vol={0.3} />
      ))}
      <Sfx s="exito" t={gr - 0.8} vol={0.4} />
      <Voz k={k} />
    </AbsoluteFill>
  );
};
