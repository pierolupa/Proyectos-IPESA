import type { TransitionPresentation, TransitionPresentationComponentProps } from "@remotion/transitions";
import React from "react";
import { AbsoluteFill, Easing, interpolate } from "remotion";

// Fundido suave: la escena que sale se acerca y se desenfoca; la que entra llega desde un poco más lejos.
const Suave: React.FC<TransitionPresentationComponentProps<Record<string, never>>> = ({ children, presentationDirection, presentationProgress }) => {
  const p = Easing.inOut(Easing.cubic)(presentationProgress);
  const entra = presentationDirection === "entering";
  const style: React.CSSProperties = entra
    ? { opacity: p, scale: String(interpolate(p, [0, 1], [0.97, 1])), filter: `blur(${interpolate(p, [0, 1], [5, 0])}px)` }
    : { opacity: 1 - p * 0.6, scale: String(interpolate(p, [0, 1], [1, 1.04])), filter: `blur(${interpolate(p, [0, 1], [0, 5])}px)` };
  return <AbsoluteFill style={style}>{children}</AbsoluteFill>;
};

export const suave = (): TransitionPresentation<Record<string, never>> => ({ component: Suave, props: {} });
