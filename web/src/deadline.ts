export class InterfaceError extends Error {}

export const pause = (milliseconds: number) =>
  new Promise<void>((resolve) => setTimeout(resolve, milliseconds));

export async function withDeadline<T>(task: Promise<T>, milliseconds: number, error: Error): Promise<T> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  try {
    return await Promise.race([
      task,
      new Promise<never>((_resolve, reject) => { timer = setTimeout(() => reject(error), milliseconds); }),
    ]);
  } finally {
    clearTimeout(timer);
  }
}
