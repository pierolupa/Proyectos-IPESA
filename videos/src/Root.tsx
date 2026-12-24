import { Composition } from "remotion";
import { MyComposition } from "./Composition";
import { DURACION_TOTAL, FPS } from "./guia/datos";
import { FPS as FPS_GUIA2 } from "./guia2/datos";
import { GuiaSimulacion } from "./guia/GuiaSimulacion";
import { duracionGuia2, Guia2 } from "./guia2/Guia2";

export const RemotionRoot: React.FC = () => {
  return (
    <>
      <Composition id="GuiaAlmacen" component={Guia2} durationInFrames={duracionGuia2()} fps={FPS_GUIA2} width={1920} height={1080} />
      <Composition id="GuiaSimulacion" component={GuiaSimulacion} durationInFrames={DURACION_TOTAL} fps={FPS} width={1920} height={1080} />
      <MyComposition />
    </>
  );
};
