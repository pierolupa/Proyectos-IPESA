import vozJson from "../data/voz.json";
import clipsJson from "../data/clips2.json";

export const FPS = 60;
export const INI = 0.5; // segundos antes de que empiece la voz en cada escena
export const FUNDIDO = Math.round(0.9 * FPS); // transición entre escenas (0,9 s)

export type Palabra = { w: string; s: number; e: number };
export type Voz = { dur: number; palabras: Palabra[] };
export const VOZ = vozJson as Record<string, Voz>;

export type MarcaClip = { k: string; t: number; paso: string; titulo: string; texto: string };
export type Foco = { t: number; tipo: "move" | "click"; x: number; y: number; w: number; h: number };
export type ClipApp = { id: string; mode: "desk" | "phone"; file: string; duracion: number; marcas: MarcaClip[]; focos: Foco[] };
export const CLIPS = Object.fromEntries((clipsJson as ClipApp[]).map((c) => [c.id, c])) as Record<string, ClipApp>;

const norm = (s: string) => s.toLowerCase().normalize("NFD").replace(/[̀-ͯ]/g, "").replace(/[^a-z0-9]/g, "");

// Segundo (dentro de la escena) en que la voz dice la palabra `w` (n-ésima aparición).
export const pal = (k: string, w: string, n = 1): number => {
  let c = 0;
  for (const p of VOZ[k].palabras) if (norm(p.w).startsWith(norm(w)) && ++c === n) return INI + p.s;
  console.warn(`palabra no encontrada: ${k} / ${w}`);
  return INI + VOZ[k].dur * 0.5;
};
export const finVoz = (k: string) => INI + VOZ[k].dur;
export const durEsc = (k: string, extra = 1.0) => Math.ceil((INI + VOZ[k].dur + extra) * FPS);
export const durClip = (id: string) => Math.floor(CLIPS[id].duracion * FPS);
