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
