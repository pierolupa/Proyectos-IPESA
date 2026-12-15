import type { Caption } from "@remotion/captions";
import narracionJson from "../data/narracion.json";
import clipsJson from "../data/clips.json";

// Datos generados al grabar: narración (texto, duración y tiempos por palabra) y clips de la app.
export type Narracion = { texto: string; duracion: number; captions: Caption[] };
export type Marca = { k: string; t: number; paso: string; titulo: string; texto: string };
export type Clip = { id: string; mode: "desk" | "phone"; file: string; duracion: number; marcas: Marca[] };

export const NARRACION = narracionJson as Record<string, Narracion>;
export const CLIPS = Object.fromEntries((clipsJson as Clip[]).map((c) => [c.id, c])) as Record<string, Clip>;

export const FPS = 30;
export const TRANSICION = 14; // cuadros de cada fundido entre escenas
export const INICIO_VOZ = 0.5; // segundos antes de que empiece la voz en una escena narrada

// Duración de una escena narrada: la voz más un respiro al final.
export const durNarrada = (k: string, extra = 1.2) => Math.ceil((INICIO_VOZ + NARRACION[k].duracion + extra) * FPS);
export const durClip = (id: string) => Math.floor(CLIPS[id].duracion * FPS);
export const DUR_TARJETA = Math.round(2.6 * FPS);
export const DUR_TITULO_SIM = Math.round(3.4 * FPS);

// Orden de las escenas; la duración total descuenta los fundidos.
export const ESCENAS: number[] = [
  durNarrada("intro"), durNarrada("obj"), durNarrada("imp"), durNarrada("roles"), durNarrada("flujo"),
  DUR_TITULO_SIM, durClip("admin-1"),
  DUR_TARJETA, durClip("pickeador"),
  DUR_TARJETA, durClip("admin-2"),
  DUR_TARJETA, durClip("inventario"),
  DUR_TARJETA, durClip("admin-3"),
  DUR_TARJETA, durClip("verificador"),
  DUR_TARJETA, durClip("admin-4"),
  durNarrada("cierre", 2.5),
];
export const DURACION_TOTAL = ESCENAS.reduce((a, b) => a + b, 0) - (ESCENAS.length - 1) * TRANSICION;
