import { Audio } from "@remotion/media";
import { Sequence, staticFile } from "remotion";
import { NARRACION } from "./datos";
import { Subtitulos } from "./Subtitulos";

// Un tramo de narración: el audio y sus subtítulos se mueven juntos.
export const Voz: React.FC<{ k: string; from: number; name: string }> = ({ k, from, name }) => {
  const n = NARRACION[k];
  return (
    <Sequence name={name} from={from} durationInFrames={Math.ceil((n.duracion + 1) * 30)}>
      <Audio name={`Voz · ${name}`} src={staticFile(`narracion/${k}.mp3`)} />
      <Subtitulos captions={n.captions} />
    </Sequence>
  );
};
