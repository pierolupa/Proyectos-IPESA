import { Video } from "@remotion/media";
import { AbsoluteFill, Easing, Interactive, interpolate, Sequence, staticFile, useCurrentFrame, useVideoConfig } from "remotion";
import { CLIPS, INICIO_VOZ, NARRACION, FPS } from "./datos";
import { Aparece, Cabecera, Fondo, Kicker, Logo, Tarjeta } from "./piezas";
import { C, F } from "./tema";
import { Voz } from "./Voz";

const voz = INICIO_VOZ * FPS;
const Contenido: React.FC<{ children: React.ReactNode; top?: number }> = ({ children, top = 150 }) => (
  <div style={{ position: "absolute", left: 120, right: 120, top, bottom: 170, display: "flex", flexDirection: "column", justifyContent: "center", fontFamily: F.sans }}>
    {children}
  </div>
);
const Titular: React.FC<{ children: React.ReactNode; size?: number }> = ({ children, size = 96 }) => (
  <div style={{ fontFamily: F.serif, fontSize: size, lineHeight: 1.02, color: C.tinta, margin: "14px 0 40px" }}>{children}</div>
);

// ---------------------------------------------------------------- Portada
const PortadaInner = () => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  return (
    <>
      <Fondo />
      <Cabecera rol="Guía de uso" />
      <Contenido>
        <Aparece delay={0.2}>
          <Kicker>Guía de uso · con simulación</Kicker>
        </Aparece>
        <Aparece delay={0.45}>
          <div style={{ display: "flex", alignItems: "center", gap: 34, margin: "26px 0 30px" }}>
            <Logo size={128} />
            <div style={{ fontFamily: F.serif, fontSize: 170, lineHeight: 0.95, color: C.tinta }}>Almacén · Picking</div>
          </div>
        </Aparece>
        <div
          style={{
            height: 8,
            borderRadius: 4,
            background: C.marca,
            width: interpolate(frame, [0.9 * fps, 2 * fps], [0, 520], { extrapolateLeft: "clamp", extrapolateRight: "clamp", easing: Easing.bezier(0.16, 1, 0.3, 1) }),
            marginBottom: 36,
          }}
        />
        <Aparece delay={1.1}>
          <div style={{ fontSize: 46, lineHeight: 1.35, color: C.gris, maxWidth: 1400 }}>
            Para qué sirve, quién la usa y cómo avanza un pedido desde el Excel hasta que se concluye.
          </div>
        </Aparece>
      </Contenido>
      <Voz name="Bienvenida" k="intro" from={voz} />
    </>
  );
};
export const Portada = Interactive.create({ Component: PortadaInner, layout: "absolute-fill" });

// ---------------------------------------------------------------- Láminas con tarjetas
const Grilla: React.FC<{ cols: number; children: React.ReactNode }> = ({ cols, children }) => (
  <div style={{ display: "grid", gridTemplateColumns: `repeat(${cols}, 1fr)`, gap: 30 }}>{children}</div>
);

const ObjetivosInner = () => (
  <>
    <Fondo />
    <Cabecera rol="Objetivos" />
    <Contenido>
      <Aparece delay={0.1}>
        <Kicker>Objetivos</Kicker>
        <Titular>Lo que buscamos</Titular>
      </Aparece>
      <Grilla cols={2}>
        <Tarjeta delay={2.1} icono="⏱" titulo="Orden" texto="Primero lo urgente y luego la fecha de solicitud más antigua." naranja />
        <Tarjeta delay={7.7} icono="✔" titulo="Exactitud" texto="Doble control: el pickeador saca y el verificador vuelve a contar." />
        <Tarjeta delay={14.2} icono="👁" titulo="Visibilidad" texto="Quién tiene cada pedido y cuánto le falta, en tiempo real." naranja />
        <Tarjeta delay={21.1} icono="🧾" titulo="Trazabilidad" texto="Queda registrado quién hizo cada paso, y cuándo." />
      </Grilla>
    </Contenido>
    <Voz name="Objetivos" k="obj" from={voz} />
  </>
);
export const Objetivos = Interactive.create({ Component: ObjetivosInner, layout: "absolute-fill" });

const ImportanciaInner = () => (
  <>
    <Fondo />
    <Cabecera rol="Importancia" />
    <Contenido>
      <Aparece delay={0.1}>
        <Kicker>Importancia</Kicker>
        <Titular>¿Por qué usarla bien?</Titular>
      </Aparece>
      <Grilla cols={3}>
        <Tarjeta grande delay={3.1} icono="📦" titulo="Menos errores de despacho" texto="Menos reclamos, devoluciones y fletes repetidos." naranja />
        <Tarjeta grande delay={10.9} icono="🔎" titulo="Faltantes a tiempo" texto="Se detectan en el picking, antes de emitir la guía." />
        <Tarjeta grande delay={15.6} icono="💾" titulo="Nada se pierde" texto="Cada cantidad se guarda al instante, aunque se apague el celular." naranja />
      </Grilla>
    </Contenido>
    <Voz name="Importancia" k="imp" from={voz} />
  </>
);
export const Importancia = Interactive.create({ Component: ImportanciaInner, layout: "absolute-fill" });

const RolesInner = () => (
  <>
    <Fondo />
    <Cabecera rol="Tipos de usuario" />
    <Contenido>
      <Aparece delay={0.1}>
        <Kicker>Tipos de usuario</Kicker>
        <Titular>Quién hace qué</Titular>
      </Aparece>
      <Grilla cols={4}>
        <Tarjeta grande delay={2.6} icono="🧭" titulo="Administrador" texto="Carga, asigna, revisa el guiado y concluye." naranja />
        <Tarjeta grande delay={8.4} icono="🛒" titulo="Pickeador" texto="Saca los materiales y registra lo que encontró." />
        <Tarjeta grande delay={13.9} icono="✅" titulo="Verificador" texto="Vuelve a contar lo pickeado." naranja />
        <Tarjeta grande delay={16.6} icono="📋" titulo="Inventario" texto="Revisa los faltantes: si existe, cuánto y dónde." />
      </Grilla>
    </Contenido>
    <Voz name="Roles" k="roles" from={voz} />
  </>
);
export const Roles = Interactive.create({ Component: RolesInner, layout: "absolute-fill" });

// ---------------------------------------------------------------- Flujo (se enciende con la voz)
const PASOS = [
  { k: "cargar", n: "1", t: "Cargar Excel", s: "Llegan los pedidos", r: "Administrador", w: /^Excel/ },
  { k: "asignar", n: "2", t: "Asignar", s: "A quién le toca", r: "Administrador", w: /^asignar/ },
  { k: "picking", n: "3", t: "Picking", s: "Sacar del rack", r: "Pickeador", w: /^picking/ },
  { k: "guiado", n: "4", t: "Guiado", s: "Revisar y emitir guía", r: "Administrador", w: /^guiado/ },
  { k: "verificar", n: "5", t: "Verificación", s: "Contar otra vez", r: "Verificador", w: /^verificaci/ },
  { k: "concluir", n: "6", t: "Concluir", s: "Pedido listo", r: "Administrador", w: /^concluir/ },
];
const tiempoPalabra = (re: RegExp, desde = 0) => {
  const caps = NARRACION.flujo.captions;
  const i = caps.findIndex((c, n) => n >= desde && re.test(c.text.trim()));
  return i < 0 ? { ms: 0, i: desde } : { ms: caps[i].startMs, i };
};
const CajaPaso: React.FC<{ n: string; t: string; s: string; r: string; encendidaMs: number }> = ({ n, t, s, r, encendidaMs }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const on = interpolate(frame, [((encendidaMs / 1000) + INICIO_VOZ) * fps, ((encendidaMs / 1000) + INICIO_VOZ) * fps + 8], [0, 1], { extrapolateLeft: "clamp", extrapolateRight: "clamp" });
  return (
    <div
      style={{
        flex: 1,
        background: C.blanco,
        borderRadius: 22,
        padding: "26px 16px",
        textAlign: "center",
        border: `3px solid ${on > 0.5 ? C.marca : "rgba(15,23,42,0.08)"}`,
        opacity: 0.35 + on * 0.65,
        translate: `0px ${-8 * on}px`,
        boxShadow: on > 0.5 ? "0 22px 44px -20px rgba(232,89,12,0.55)" : "none",
      }}
    >
      <div style={{ width: 60, height: 60, borderRadius: 30, margin: "0 auto 14px", background: on > 0.5 ? C.marca : C.rack, color: C.blanco, fontSize: 30, fontWeight: 800, display: "grid", placeItems: "center" }}>
        {n}
      </div>
      <div style={{ fontSize: 32, fontWeight: 700, color: C.tinta }}>{t}</div>
      <div style={{ fontSize: 24, color: C.gris, marginTop: 8, lineHeight: 1.3 }}>{s}</div>
      <div style={{ display: "inline-block", marginTop: 14, fontSize: 19, fontWeight: 700, color: C.rack, background: "rgba(31,79,163,0.09)", borderRadius: 999, padding: "6px 14px" }}>
        {r}
      </div>
    </div>
  );
};
const FlujoInner = () => {
  let desde = 0;
  const tiempos = PASOS.map((p) => {
    const r = tiempoPalabra(p.w, desde);
    desde = r.i + 1;
    return r.ms;
  });
  const inv = tiempoPalabra(/^inventario/, desde).ms;
  return (
    <>
      <Fondo />
      <Cabecera rol="Flujo de trabajo" />
      <Contenido>
        <Aparece delay={0.1}>
          <Kicker>Flujo de trabajo</Kicker>
          <Titular>El camino de un pedido</Titular>
        </Aparece>
        <div style={{ display: "flex", alignItems: "stretch", gap: 14 }}>
          {PASOS.map((p, i) => (
            <div key={p.k} style={{ display: "contents" }}>
              {i > 0 && <div style={{ alignSelf: "center", fontSize: 36, color: C.grisClaro }}>→</div>}
              <CajaPaso n={p.n} t={p.t} s={p.s} r={p.r} encendidaMs={tiempos[i]} />
            </div>
          ))}
        </div>
        <div style={{ display: "flex", justifyContent: "center", marginTop: 34 }}>
          <div style={{ width: 640, display: "flex" }}>
            <CajaPaso n="!" t="Faltantes → Inventario" s="Lo que no se encontró en el picking" r="Inventario" encendidaMs={inv} />
          </div>
        </div>
      </Contenido>
      <Voz name="Flujo" k="flujo" from={voz} />
    </>
  );
};
export const Flujo = Interactive.create({ Component: FlujoInner, layout: "absolute-fill" });

// ---------------------------------------------------------------- Separadores
const TituloSimulacionInner = () => (
  <>
    <Fondo />
    <Cabecera rol="Simulación" />
    <Contenido>
      <Aparece delay={0.1}>
        <Kicker>Simulación</Kicker>
      </Aparece>
      <Aparece delay={0.3}>
        <div style={{ fontFamily: F.serif, fontSize: 150, lineHeight: 1, color: C.tinta, margin: "20px 0 30px" }}>Un pedido para Trujillo</div>
      </Aparece>
      <Aparece delay={0.7}>
        <div style={{ fontSize: 44, color: C.gris }}>
          Entrega <span style={{ fontFamily: F.mono, color: C.tinta }}>81130102</span> · 3 materiales · lo seguiremos por todos los roles
        </div>
      </Aparece>
    </Contenido>
  </>
);
export const TituloSimulacion = Interactive.create({ Component: TituloSimulacionInner, layout: "absolute-fill" });

const TarjetaRolInner: React.FC<{ antes: string; titulo: string; rol: string; dispositivo: string }> = ({ antes, titulo, rol, dispositivo }) => (
  <>
    <AbsoluteFill style={{ background: `linear-gradient(135deg, ${C.rack}, ${C.rackOscuro})` }} />
    <div style={{ position: "absolute", left: 0, right: 0, bottom: 0, height: 10, background: C.marcaClaro }} />
    <Contenido top={80}>
      <Aparece delay={0.05}>
        <div style={{ fontFamily: F.mono, fontWeight: 600, color: "#ffd1a8", fontSize: 30, letterSpacing: "0.12em", textTransform: "uppercase" }}>{antes}</div>
      </Aparece>
      <Aparece delay={0.2}>
        <div style={{ fontFamily: F.serif, fontSize: 160, lineHeight: 1, color: C.blanco, margin: "22px 0 34px" }}>{titulo}</div>
      </Aparece>
      <Aparece delay={0.4}>
        <div style={{ display: "flex", gap: 18 }}>
          <div style={{ fontSize: 34, fontWeight: 700, color: C.blanco, background: C.marca, borderRadius: 999, padding: "10px 28px" }}>{rol}</div>
          <div style={{ fontSize: 34, fontWeight: 600, color: C.blanco, border: "2px solid rgba(255,255,255,0.4)", borderRadius: 999, padding: "8px 26px" }}>{dispositivo}</div>
        </div>
      </Aparece>
    </Contenido>
  </>
);
export const TarjetaRol = Interactive.create({ Component: TarjetaRolInner, layout: "absolute-fill" });

// ---------------------------------------------------------------- Clips de la app
const ETAPAS = [
  { k: "cargar", t: "Cargar" },
  { k: "asignar", t: "Asignar" },
  { k: "picking", t: "Picking" },
  { k: "guiado", t: "Guiado" },
  { k: "inventario", t: "Inventario" },
  { k: "verificar", t: "Verificación" },
  { k: "concluir", t: "Concluir" },
];
const ETAPA_DE: Record<string, string> = {
  a_lista: "cargar", a_excel: "cargar", a_urg: "asignar", a_asig: "asignar",
  p_home: "picking", p_ok: "picking", p_ubic: "picking", p_falta: "picking", p_fin: "picking",
  a_guiado: "guiado", i_rev: "inventario", a_valid: "verificar", v_ver: "verificar",
  a_concl: "concluir", a_linea: "concluir", a_dash: "concluir",
};
const Recorrido: React.FC<{ rol: string; etapa: string }> = ({ rol, etapa }) => {
  const actual = ETAPAS.findIndex((e) => e.k === etapa);
  return (
    <div style={{ position: "absolute", left: 60, right: 60, top: 26, height: 52, display: "flex", alignItems: "center", gap: 14, fontFamily: F.sans }}>
      <Logo size={44} />
      <div style={{ fontSize: 24, fontWeight: 700, color: C.blanco, background: C.marca, borderRadius: 999, padding: "8px 20px" }}>{rol}</div>
      <div style={{ marginLeft: "auto", display: "flex", alignItems: "center", gap: 8 }}>
        {ETAPAS.map((e, i) => (
          <div key={e.k} style={{ display: "flex", alignItems: "center", gap: 8 }}>
            {i > 0 && <div style={{ width: 18, height: 2, background: i <= actual ? C.marca : "rgba(15,23,42,0.15)" }} />}
            <div
              style={{
                fontSize: 20,
                fontWeight: 700,
                padding: "7px 15px",
                borderRadius: 999,
                color: i === actual ? C.blanco : i < actual ? C.marca : C.grisClaro,
                background: i === actual ? C.marca : i < actual ? "rgba(232,89,12,0.1)" : "rgba(15,23,42,0.05)",
              }}
            >
              {i < actual ? "✓ " : ""}
              {e.t}
            </div>
          </div>
        ))}
      </div>
    </div>
  );
};

const PasoCard: React.FC<{ paso: string; titulo: string; texto: string; telefono: boolean }> = ({ paso, titulo, texto, telefono }) => (
  <Aparece delay={0} dy={20}>
    <div style={{ fontFamily: F.mono, fontWeight: 600, color: C.marca, fontSize: telefono ? 30 : 24, letterSpacing: "0.1em", textTransform: "uppercase" }}>{paso}</div>
    <div style={{ fontFamily: F.serif, fontSize: telefono ? 96 : 64, lineHeight: 1.02, color: C.tinta, margin: "14px 0 22px" }}>{titulo}</div>
    <div style={{ fontFamily: F.sans, fontSize: telefono ? 40 : 30, lineHeight: 1.42, color: C.gris }}>{texto}</div>
  </Aparece>
);

const Laptop: React.FC<{ src: string; url: string }> = ({ src, url }) => {
  const w = 1248, h = 780; // 1440×900 escalado
  return (
    <div style={{ position: "absolute", left: 60, top: 104, width: w, borderRadius: 18, overflow: "hidden", background: C.blanco, boxShadow: "0 40px 90px -30px rgba(15,23,42,0.45), 0 0 0 1px rgba(15,23,42,0.1)" }}>
      <div style={{ height: 40, background: "#e9e6df", display: "flex", alignItems: "center", gap: 8, padding: "0 16px", borderBottom: "1px solid rgba(0,0,0,0.06)" }}>
        {[0, 1, 2].map((i) => (
          <div key={i} style={{ width: 12, height: 12, borderRadius: 6, background: "#d4cfc4" }} />
        ))}
        <div style={{ marginLeft: 18, background: C.blanco, borderRadius: 8, padding: "4px 14px", fontSize: 16, color: "#64748b", fontFamily: F.mono }}>{url}</div>
      </div>
      <Video name="Pantalla" src={src} muted style={{ width: w, height: h, display: "block" }} />
    </div>
  );
};

const Celular: React.FC<{ src: string }> = ({ src }) => {
  const h = 772, w = Math.round((h * 780) / 1688);
  return (
    <div style={{ position: "absolute", left: 300, top: 100, padding: 16, borderRadius: 64, background: "#111", boxShadow: "0 44px 90px -24px rgba(15,23,42,0.6)" }}>
      <div style={{ width: w, height: h, borderRadius: 48, overflow: "hidden", background: C.blanco }}>
        <Video name="Pantalla del celular" src={src} muted style={{ width: w, height: h, display: "block" }} />
      </div>
    </div>
  );
};

const ClipAppInner: React.FC<{ clip: string; rol: string; url: string }> = ({ clip, rol, url }) => {
  const c = CLIPS[clip];
  const tel = c.mode === "phone";
  const marcas = c.marcas;
  return (
    <>
      <Fondo />
      {marcas.map((m, i) => {
        const from = i === 0 ? 0 : Math.round(m.t * FPS);
        const hasta = i === marcas.length - 1 ? Math.floor(c.duracion * FPS) : Math.round(marcas[i + 1].t * FPS);
        return (
          <Sequence key={m.k} name={`Paso · ${m.titulo}`} from={from} durationInFrames={Math.max(1, hasta - from)} layout="none">
            <Recorrido rol={rol} etapa={ETAPA_DE[m.k]} />
            <div style={{ position: "absolute", left: tel ? 860 : 1360, right: tel ? 160 : 56, top: 120, bottom: 190, display: "flex", flexDirection: "column", justifyContent: "center" }}>
              <PasoCard paso={m.paso} titulo={m.titulo} texto={m.texto} telefono={tel} />
            </div>
          </Sequence>
        );
      })}
      {tel ? <Celular src={staticFile(c.file)} /> : <Laptop src={staticFile(c.file)} url={url} />}
      {marcas.map((m) => (
        <Voz key={m.k} name={m.titulo} k={m.k} from={Math.round(m.t * FPS)} />
      ))}
    </>
  );
};
export const ClipApp = Interactive.create({ Component: ClipAppInner, layout: "absolute-fill" });

// ---------------------------------------------------------------- Cierre
const CierreInner = () => (
  <>
    <Fondo />
    <Cabecera rol="Buenas prácticas" />
    <Contenido>
      <Aparece delay={0.1}>
        <Kicker>Buenas prácticas</Kicker>
        <Titular>Para que cada pedido salga bien</Titular>
      </Aparece>
      <Grilla cols={2}>
        <Tarjeta delay={3.4} icono="📅" titulo="Orden" texto="Primero lo urgente y lo más antiguo." naranja />
        <Tarjeta delay={6.1} icono="📍" titulo="Ubicación real" texto="Registra de dónde sacaste el material." />
        <Tarjeta delay={8.4} icono="⚠" titulo="Faltantes" texto="No se esconden: se registran." naranja />
        <Tarjeta delay={9.3} icono="🏁" titulo="Finaliza" texto="Cierra cada tarea al terminar." />
      </Grilla>
    </Contenido>
    <Voz name="Cierre" k="cierre" from={voz} />
  </>
);
export const Cierre = Interactive.create({ Component: CierreInner, layout: "absolute-fill" });
