import { Audio } from "@remotion/media";
import { linearTiming, TransitionSeries } from "@remotion/transitions";
import { suave } from "./transicion";
import React from "react";
import { AbsoluteFill, interpolate, staticFile } from "remotion";
import { beatAlmacen, beatCarga, beatDespacho, beatGuiado, beatInventario, beatPicking, beatVerifica } from "./beats";
import { EscenaClip } from "./Clip";
import { durClip, durEsc, FPS, FUNDIDO } from "./datos";
import { Cierre, Equipo, Intro, PorQue } from "./Escenas";
import { EscenaMapa, GuionMapa } from "./Mapa";
import { ELENCO } from "./Persona";
import { Etapa, Hud, Voz } from "./piezas";

type Esc = { nombre: string; dur: number; el: React.ReactNode };

const mapa = (nombre: string, k: string, g: GuionMapa & { fin?: number }, etapa: Etapa, hora: string, extra = 1.5, concluido = false): Esc => ({
  nombre,
  dur: Math.ceil(((g.fin ?? 0) > 0 ? g.fin! + extra : 0) * FPS) || durEsc(k, extra),
  el: (
    <AbsoluteFill>
      <EscenaMapa g={g} />
      <Hud etapa={etapa} hora={hora} concluido={concluido} />
      <Voz k={k} />
    </AbsoluteFill>
  ),
});
const clip = (id: string, quien: keyof typeof ELENCO, hora: string): Esc => ({ nombre: `App · ${id}`, dur: durClip(id), el: <EscenaClip id={id} quien={quien} hora={hora} /> });

export function escenas(): Esc[] {
  const alm = beatAlmacen();
  return [
    { nombre: "Portada", dur: durEsc("intro", 1.2), el: <Intro /> },
    { nombre: "Por qué importa", dur: durEsc("porque", 1.2), el: <PorQue /> },
    { nombre: "El equipo", dur: durEsc("equipo", 1.4), el: <Equipo /> },
    {
      nombre: "El almacén",
      dur: durEsc("almacen", 1.4),
      el: (
        <AbsoluteFill>
          <EscenaMapa g={alm} />
          <Voz k="almacen" />
        </AbsoluteFill>
      ),
    },
    mapa("08:00 · La carga", "s_carga", { ...beatCarga(), fin: 0 }, "cargar", "08:00", 1.8),
    clip("admin-1", "eduard", "08:02"),
    mapa("08:15 · Picking", "s_picking", beatPicking(), "picking", "08:15", 1.5),
    clip("pickeador", "pancho", "08:18"),
    mapa("08:40 · Guiado", "s_guiado", beatGuiado(), "guiado", "08:40", 1.0),
    clip("admin-2", "eduard", "08:42"),
    mapa("09:00 · Inventario", "s_inventario", beatInventario(), "inventario", "09:00", 1.5),
    clip("inventario", "emerson", "09:05"),
    clip("admin-3", "eduard", "09:12"),
    mapa("09:20 · Verificación", "s_verifica", beatVerifica(), "verificar", "09:20", 1.5),
    clip("verificador", "victor", "09:24"),
    mapa("10:00 · Despacho", "s_despacho", beatDespacho(), "concluir", "10:00", 1.0, true),
    clip("admin-4", "eduard", "10:02"),
    { nombre: "Cierre", dur: durEsc("cierre", 3.2), el: <Cierre /> },
  ];
}
export const duracionGuia2 = () => {
  const e = escenas();
  return e.reduce((a, x) => a + x.dur, 0) - (e.length - 1) * FUNDIDO;
};

export const Guia2: React.FC = () => {
  const e = escenas();
  const total = duracionGuia2();
  // centro de cada transición: ahí la música sube un poco y acompaña el corte
  const cortes: number[] = [];
  e.reduce((ini, x, i) => { if (i > 0) cortes.push(ini + FUNDIDO / 2); return ini + x.dur - FUNDIDO; }, 0);
  const musica = (f: number) => {
    const ola = Math.max(0, ...cortes.map((c) => Math.exp(-(((f - c) / (1.1 * FPS)) ** 2))));
    const borde = interpolate(f, [0, 1.5 * FPS, total - 3 * FPS, total - 5], [0, 1, 1, 0], { extrapolateLeft: "clamp", extrapolateRight: "clamp" });
    return (0.12 + 0.11 * ola) * borde;
  };
  return (
    <AbsoluteFill style={{ background: "#060d22" }}>
      <TransitionSeries>
        {e.flatMap((x, i) => [
          ...(i > 0 ? [<TransitionSeries.Transition key={`t${i}`} presentation={suave()} timing={linearTiming({ durationInFrames: FUNDIDO })} />] : []),
          <TransitionSeries.Sequence key={x.nombre} name={x.nombre} durationInFrames={x.dur}>
            {x.el}
          </TransitionSeries.Sequence>,
        ])}
      </TransitionSeries>
      <Audio
        src={staticFile("sonido/musica.mp3")}
        name="Música"
        volume={musica}
      />
    </AbsoluteFill>
  );
};
