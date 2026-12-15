import { ROL, RolId } from "./tema";

export type Aspecto = {
  rol: RolId;
  piel: string;
  pelo: string;
  peinado: "corto" | "mono" | "cola" | "rapado";
  casco?: string;
  lentes?: boolean;
  barba?: boolean;
  camisa: string;
  pantalon: string;
  dispositivo: "celular" | "laptop" | "tablet";
};

export const ELENCO: Record<"eduard" | "pancho" | "victor" | "emerson", Aspecto & { nombre: string }> = {
  eduard: { nombre: "Eduard", rol: "admin", piel: "#c68863", pelo: "#1c1410", peinado: "corto", barba: true, camisa: "#e2e8f0", pantalon: "#1e293b", dispositivo: "laptop" },
  pancho: { nombre: "Pancho", rol: "pick", piel: "#a86b47", pelo: "#111111", peinado: "corto", casco: "#facc15", camisa: "#334155", pantalon: "#1e3a5f", dispositivo: "celular" },
  victor: { nombre: "Víctor", rol: "verif", piel: "#7a4b2f", pelo: "#1a1a1a", peinado: "rapado", casco: "#f8fafc", lentes: true, camisa: "#475569", pantalon: "#27303f", dispositivo: "celular" },
  emerson: { nombre: "Emerson", rol: "inv", piel: "#d39b76", pelo: "#2a1a10", peinado: "corto", casco: "#e0e7ff", camisa: "#3f3f5a", pantalon: "#312e81", dispositivo: "tablet" },
};

// Persona ilustrada de frente. `paso` (0..1 cíclico) mueve piernas y brazos al caminar;
// `usando` levanta el dispositivo. Los pies quedan en (50, 220) del viewBox.
export const Persona: React.FC<{ a: Aspecto; alto: number; paso?: number; caminando?: boolean; usando?: boolean; mirando?: 1 | -1 }> = ({
  a,
  alto,
  paso = 0,
  caminando = false,
  usando = false,
  mirando = 1,
}) => {
  const vest = ROL[a.rol].color;
  const ang = caminando ? Math.sin(paso * Math.PI * 2) * 22 : 0;
  const rebote = caminando ? Math.abs(Math.sin(paso * Math.PI * 2)) * -3 : 0;
  const brazoDisp = usando ? -14 : -ang * 0.8;
  const brazoTras = usando ? 14 : ang * 0.8;
  const esAdmin = a.rol === "admin";
  return (
    <svg width={(alto * 100) / 230} height={alto} viewBox="0 0 100 230" style={{ overflow: "visible", display: "block" }}>
      <ellipse cx={50} cy={221} rx={26} ry={6} fill="rgba(0,0,0,0.35)" />
      <g transform={`translate(${mirando === -1 ? 100 : 0} 0) scale(${mirando} 1)`}>
        <g transform={`translate(0 ${rebote})`}>
          {/* piernas */}
          {[ang, -ang].map((g, i) => (
            <g key={i} transform={`rotate(${g} ${42 + i * 16} 140)`}>
              <rect x={35 + i * 16} y={136} width={14} height={72} rx={6} fill={a.pantalon} />
              <rect x={32 + i * 16} y={203} width={20} height={10} rx={5} fill="#0f172a" />
            </g>
          ))}
          {/* brazo trasero */}
          <g transform={`rotate(${brazoTras} 30 78)`}>
            <rect x={23} y={74} width={12} height={58} rx={6} fill={esAdmin ? vest : a.camisa} />
            <circle cx={29} cy={134} r={6.5} fill={a.piel} />
          </g>
          {/* torso */}
          <rect x={27} y={68} width={46} height={76} rx={14} fill={a.camisa} />
          {esAdmin ? (
            <>
              <path d="M27 82 Q27 68 41 68 L50 96 L59 68 Q73 68 73 82 L73 144 L27 144 Z" fill={vest} />
              <path d="M44 70 L50 96 L56 70 Z" fill={a.camisa} />
              <rect x={60} y={104} width={8} height={2.5} rx={1} fill="#dbeafe" />
            </>
          ) : (
            <>
              <path d="M27 84 Q27 68 40 68 L45 68 L45 144 L27 144 Z" fill={vest} />
              <path d="M55 68 L60 68 Q73 68 73 84 L73 144 L55 144 Z" fill={vest} />
              <rect x={27} y={112} width={18} height={5} fill="#e5e7eb" opacity={0.9} />
              <rect x={55} y={112} width={18} height={5} fill="#e5e7eb" opacity={0.9} />
              <rect x={27} y={126} width={18} height={5} fill="#e5e7eb" opacity={0.9} />
              <rect x={55} y={126} width={18} height={5} fill="#e5e7eb" opacity={0.9} />
            </>
          )}
          <rect x={27} y={138} width={46} height={7} rx={3} fill="#0f172a" opacity={0.85} />
          {/* cabeza */}
          <rect x={44} y={56} width={12} height={14} rx={4} fill={a.piel} />
          {a.peinado === "cola" && <path d="M66 34 Q82 46 74 70 Q70 54 62 46 Z" fill={a.pelo} />}
          {a.peinado === "mono" && <circle cx={50} cy={17} r={10} fill={a.pelo} />}
          <circle cx={50} cy={40} r={20} fill={a.piel} />
          {a.peinado === "mono" && <path d="M30 40 Q30 18 50 18 Q70 18 70 40 Q66 28 50 27 Q36 28 30 40 Z" fill={a.pelo} />}
          {a.peinado === "corto" && !a.casco && <path d="M30 38 Q30 18 50 18 Q70 18 70 38 Q62 27 50 28 Q38 27 30 38 Z" fill={a.pelo} />}
          {a.peinado === "cola" && !a.casco && <path d="M30 40 Q30 18 50 18 Q70 18 70 40 Q60 26 48 28 Q36 30 30 40 Z" fill={a.pelo} />}
          <circle cx={43} cy={41} r={2.3} fill="#1e1b18" />
          <circle cx={57} cy={41} r={2.3} fill="#1e1b18" />
          {a.barba && <path d="M31 42 Q32 62 50 63 Q68 62 69 42 Q66 55 50 56 Q34 55 31 42 Z" fill={a.pelo} />}
          <path d="M44 49 Q50 54 56 49" stroke={a.barba ? "#f1d3c0" : "#5b2f20"} strokeWidth={2.2} fill="none" strokeLinecap="round" />
          {a.lentes && (
            <g stroke="#111827" strokeWidth={1.8} fill="rgba(255,255,255,0.15)">
              <circle cx={43} cy={41} r={5.5} />
              <circle cx={57} cy={41} r={5.5} />
              <path d="M48.5 41 L51.5 41" />
            </g>
          )}
          {a.casco && (
            <>
              <path d="M28 34 Q28 12 50 12 Q72 12 72 34 Z" fill={a.casco} />
              <rect x={24} y={31} width={52} height={6} rx={3} fill={a.casco} />
              <rect x={47} y={13} width={6} height={20} rx={3} fill="rgba(0,0,0,0.12)" />
            </>
          )}
          {/* brazo delantero con dispositivo */}
          <g transform={`rotate(${brazoDisp} 70 78)`}>
            <rect x={65} y={74} width={12} height={58} rx={6} fill={esAdmin ? vest : a.camisa} />
            <circle cx={71} cy={134} r={6.5} fill={a.piel} />
            {!usando && a.dispositivo === "celular" && <rect x={64} y={128} width={14} height={24} rx={3} fill="#0b1020" stroke="#94a3b8" strokeWidth={1.4} />}
            {!usando && a.dispositivo === "tablet" && <rect x={60} y={126} width={22} height={30} rx={3} fill="#0b1020" stroke="#c4b5fd" strokeWidth={1.4} />}
          </g>
          {usando && a.dispositivo !== "laptop" && (
            <g>
              <rect x={a.dispositivo === "tablet" ? 36 : 40} y={96} width={a.dispositivo === "tablet" ? 28 : 20} height={a.dispositivo === "tablet" ? 34 : 32} rx={4} fill="#0b1020" stroke="#e2e8f0" strokeWidth={1.6} />
              <rect x={a.dispositivo === "tablet" ? 39 : 43} y={100} width={a.dispositivo === "tablet" ? 22 : 14} height={a.dispositivo === "tablet" ? 26 : 22} rx={2} fill="#60a5fa" opacity={0.9} />
              <circle cx={a.dispositivo === "tablet" ? 36 : 40} cy={124} r={6} fill={a.piel} />
              <circle cx={a.dispositivo === "tablet" ? 64 : 60} cy={124} r={6} fill={a.piel} />
            </g>
          )}
          {a.dispositivo === "laptop" && (
            <g transform="translate(14 112)">
              <rect x={0} y={0} width={30} height={20} rx={2} fill="#cbd5e1" transform="rotate(-6)" />
            </g>
          )}
        </g>
      </g>
    </svg>
  );
};
