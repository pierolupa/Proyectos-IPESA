/**
 * Note: When using the Node.JS APIs, the config file
 * doesn't apply. Instead, pass options directly to the APIs.
 *
 * All configuration options: https://remotion.dev/docs/config
 */

import { Config } from "@remotion/cli/config";

Config.setRspack(true);
Config.setVideoImageFormat("jpeg");
Config.setOverwriteOutput(true);
Config.setDefaultPremountInSeconds(2);

// En la nube de Claude Code no se puede descargar el navegador de render
// (remotion.media está bloqueado): se usa el que trae el contenedor.
// En otras máquinas esta ruta no existe y Remotion usa el suyo.
import { existsSync } from "node:fs";
const HEADLESS_SHELL = "/opt/pw-browsers/chromium_headless_shell";
if (existsSync(HEADLESS_SHELL)) {
  Config.setBrowserExecutable(HEADLESS_SHELL);
}
