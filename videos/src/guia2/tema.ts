import "../guia/tema"; // carga las fuentes locales (Archivo, IBM Plex Mono, Instrument Serif)
export { F } from "../guia/tema";

// Paleta del modo oscuro de la app: noche azul, vidrio, píldoras blancas y naranja de marca.
export const D = {
  noche: "#060d22",
  noche2: "#0b1734",
  vidrio: "rgba(255,255,255,0.06)",
  vidrioBorde: "rgba(255,255,255,0.12)",
  linea: "rgba(255,255,255,0.08)",
  tinta: "#f5f3ee",
  suave: "#a7b0c6",
  tenue: "#6b7591",
  marca: "#e8590c",
  marcaClaro: "#ff8a3d",
  ok: "#22c55e",
  aviso: "#f59e0b",
};

// Color de cada rol (chaleco, etiquetas y avisos).
export const ROL = {
  admin: { color: "#3b82f6", nombre: "Administradora" },
  pick: { color: "#ff7a1a", nombre: "Pickeador" },
  verif: { color: "#22c55e", nombre: "Verificador" },
  inv: { color: "#a78bfa", nombre: "Inventario" },
} as const;
export type RolId = keyof typeof ROL;
