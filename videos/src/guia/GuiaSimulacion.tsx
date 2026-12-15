import { fade } from "@remotion/transitions/fade";
import { linearTiming, TransitionSeries } from "@remotion/transitions";
import { AbsoluteFill } from "remotion";
import { DUR_TARJETA, DUR_TITULO_SIM, durClip, durNarrada, TRANSICION } from "./datos";
import { Cierre, ClipApp, Flujo, Importancia, Objetivos, Portada, Roles, TarjetaRol, TituloSimulacion } from "./Escenas";
import { C } from "./tema";

const URL = "almacen-picking.vercel.app";
const FUNDIDO = fade();
const TIEMPO = linearTiming({ durationInFrames: TRANSICION });

// Video completo: guía (qué es, para qué, quién) + simulación de un pedido de punta a punta.
export const GuiaSimulacion: React.FC = () => (
  <AbsoluteFill style={{ backgroundColor: C.papel }}>
    <TransitionSeries>
      <TransitionSeries.Sequence name="Portada" durationInFrames={durNarrada("intro")}>
        <Portada />
      </TransitionSeries.Sequence>
      <TransitionSeries.Transition presentation={FUNDIDO} timing={TIEMPO} />
      <TransitionSeries.Sequence name="Objetivos" durationInFrames={durNarrada("obj")}>
        <Objetivos />
      </TransitionSeries.Sequence>
      <TransitionSeries.Transition presentation={FUNDIDO} timing={TIEMPO} />
      <TransitionSeries.Sequence name="Importancia" durationInFrames={durNarrada("imp")}>
        <Importancia />
      </TransitionSeries.Sequence>
      <TransitionSeries.Transition presentation={FUNDIDO} timing={TIEMPO} />
      <TransitionSeries.Sequence name="Roles" durationInFrames={durNarrada("roles")}>
        <Roles />
      </TransitionSeries.Sequence>
      <TransitionSeries.Transition presentation={FUNDIDO} timing={TIEMPO} />
      <TransitionSeries.Sequence name="Flujo" durationInFrames={durNarrada("flujo")}>
        <Flujo />
      </TransitionSeries.Sequence>
      <TransitionSeries.Transition presentation={FUNDIDO} timing={TIEMPO} />
      <TransitionSeries.Sequence name="Título simulación" durationInFrames={DUR_TITULO_SIM}>
        <TituloSimulacion />
      </TransitionSeries.Sequence>
      <TransitionSeries.Transition presentation={FUNDIDO} timing={TIEMPO} />
      <TransitionSeries.Sequence name="Admin · Cargar y asignar" durationInFrames={durClip("admin-1")}>
        <ClipApp clip="admin-1" rol="Administrador · Carla" url={URL} />
      </TransitionSeries.Sequence>
      <TransitionSeries.Transition presentation={FUNDIDO} timing={TIEMPO} />
      <TransitionSeries.Sequence name="Tarjeta · Pickeador" durationInFrames={DUR_TARJETA}>
        <TarjetaRol antes="Mientras tanto…" titulo="El celular de Juan" rol="Pickeador" dispositivo="Celular" />
      </TransitionSeries.Sequence>
      <TransitionSeries.Transition presentation={FUNDIDO} timing={TIEMPO} />
      <TransitionSeries.Sequence name="Pickeador · Picking" durationInFrames={durClip("pickeador")}>
        <ClipApp clip="pickeador" rol="Pickeador · Juan" url={URL} />
      </TransitionSeries.Sequence>
      <TransitionSeries.Transition presentation={FUNDIDO} timing={TIEMPO} />
      <TransitionSeries.Sequence name="Tarjeta · Guiado" durationInFrames={DUR_TARJETA}>
        <TarjetaRol antes="De vuelta en la oficina" titulo="Guiado" rol="Administrador" dispositivo="Computadora" />
      </TransitionSeries.Sequence>
      <TransitionSeries.Transition presentation={FUNDIDO} timing={TIEMPO} />
      <TransitionSeries.Sequence name="Admin · Guiado" durationInFrames={durClip("admin-2")}>
        <ClipApp clip="admin-2" rol="Administrador · Carla" url={URL} />
      </TransitionSeries.Sequence>
      <TransitionSeries.Transition presentation={FUNDIDO} timing={TIEMPO} />
      <TransitionSeries.Sequence name="Tarjeta · Inventario" durationInFrames={DUR_TARJETA}>
        <TarjetaRol antes="Inventario" titulo="Rosa revisa los faltantes" rol="Inventario" dispositivo="Celular" />
      </TransitionSeries.Sequence>
      <TransitionSeries.Transition presentation={FUNDIDO} timing={TIEMPO} />
      <TransitionSeries.Sequence name="Inventario · Revisión" durationInFrames={durClip("inventario")}>
        <ClipApp clip="inventario" rol="Inventario · Rosa" url={URL} />
      </TransitionSeries.Sequence>
      <TransitionSeries.Transition presentation={FUNDIDO} timing={TIEMPO} />
      <TransitionSeries.Sequence name="Tarjeta · Validación" durationInFrames={DUR_TARJETA}>
        <TarjetaRol antes="El administrador" titulo="Pasa a validación" rol="Administrador" dispositivo="Computadora" />
      </TransitionSeries.Sequence>
      <TransitionSeries.Transition presentation={FUNDIDO} timing={TIEMPO} />
      <TransitionSeries.Sequence name="Admin · Validación" durationInFrames={durClip("admin-3")}>
        <ClipApp clip="admin-3" rol="Administrador · Carla" url={URL} />
      </TransitionSeries.Sequence>
      <TransitionSeries.Transition presentation={FUNDIDO} timing={TIEMPO} />
      <TransitionSeries.Sequence name="Tarjeta · Verificador" durationInFrames={DUR_TARJETA}>
        <TarjetaRol antes="El celular de Luis" titulo="Verificación" rol="Verificador" dispositivo="Celular" />
      </TransitionSeries.Sequence>
      <TransitionSeries.Transition presentation={FUNDIDO} timing={TIEMPO} />
      <TransitionSeries.Sequence name="Verificador · Conteo" durationInFrames={durClip("verificador")}>
        <ClipApp clip="verificador" rol="Verificador · Luis" url={URL} />
      </TransitionSeries.Sequence>
      <TransitionSeries.Transition presentation={FUNDIDO} timing={TIEMPO} />
      <TransitionSeries.Sequence name="Tarjeta · Concluir" durationInFrames={DUR_TARJETA}>
        <TarjetaRol antes="Cierre" titulo="Concluir" rol="Administrador" dispositivo="Computadora" />
      </TransitionSeries.Sequence>
      <TransitionSeries.Transition presentation={FUNDIDO} timing={TIEMPO} />
      <TransitionSeries.Sequence name="Admin · Concluir" durationInFrames={durClip("admin-4")}>
        <ClipApp clip="admin-4" rol="Administrador · Carla" url={URL} />
      </TransitionSeries.Sequence>
      <TransitionSeries.Transition presentation={FUNDIDO} timing={TIEMPO} />
      <TransitionSeries.Sequence name="Cierre" durationInFrames={durNarrada("cierre", 2.5)}>
        <Cierre />
      </TransitionSeries.Sequence>
    </TransitionSeries>
  </AbsoluteFill>
);
