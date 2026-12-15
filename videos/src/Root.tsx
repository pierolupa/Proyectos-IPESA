import { Composition } from "remotion";
import { MyComposition } from "./Composition";
import { DURACION_TOTAL, FPS } from "./guia/datos";
import { GuiaSimulacion } from "./guia/GuiaSimulacion";

export const RemotionRoot: React.FC = () => {
  return (
    <>
      <Composition id="GuiaSimulacion" component={GuiaSimulacion} durationInFrames={DURACION_TOTAL} fps={FPS} width={1920} height={1080} />
      <MyComposition />
    </>
  );
};
