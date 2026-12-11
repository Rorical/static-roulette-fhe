// Sepolia observations, including RPC confirmation polling. These are estimates,
// so exceeding one never advances the transport to another stage.
export const waitEstimates = {
  tx: 1_500,
  block: 12_000,
  kms: 5_000,
  rx: 8_000,
  peer: 15_000,
  clear: 0,
} as const;

export type ProgressStage = keyof typeof waitEstimates;

export const timingEnabled = import.meta.env.VITE_DEBUG_TIMING === "1";

export function timing(stage: string, started: number): void {
  if (timingEnabled) {
    console.debug("Static Roulette timing", stage, Math.round(performance.now() - started));
  }
}

export async function timed<T>(stage: string, task: Promise<T>): Promise<T> {
  if (!timingEnabled) return task;
  const started = performance.now();
  try {
    return await task;
  } finally {
    timing(stage, started);
  }
}
