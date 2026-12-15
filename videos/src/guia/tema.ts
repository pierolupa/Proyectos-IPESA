import { loadFont } from "@remotion/fonts";
import { staticFile } from "remotion";

// Fuentes locales (public/fuentes): el navegador de render no descarga de Google Fonts.
const fuente = (family: string, archivo: string, weight: string) => loadFont({ family, url: staticFile(`fuentes/${archivo}`), weight, format: "woff2" });
fuente("Archivo", "archivo.woff2", "400 800");
fuente("IBM Plex Mono", "plexmono-500.woff2", "500");
fuente("IBM Plex Mono", "plexmono-600.woff2", "600");
fuente("Instrument Serif", "instrumentserif.woff2", "400");

// Colores de la app Almacén · Picking
export const C = {
  rack: "#1f4fa3",
  rackOscuro: "#16306a",
  marca: "#e8590c",
  marcaClaro: "#f08a24",
  tinta: "#0f172a",
  papel: "#f4f1ea",
  gris: "#475569",
  grisClaro: "#94a3b8",
  blanco: "#ffffff",
};

export const F = {
  sans: "Archivo, sans-serif",
  mono: "'IBM Plex Mono', monospace",
  serif: "'Instrument Serif', serif",
};
