import { createBridge } from "./bridge";
import "./shell.css";

interface GodotEngine {
  startGame(config: { executable: string; mainPack: string; canvas: HTMLCanvasElement; locale: string }): Promise<void>;
}

declare global {
  interface Window {
    Engine: new () => GodotEngine;
    staticRoulette: ReturnType<typeof createBridge>;
  }
}

window.staticRoulette = createBridge();

const chinese = document.documentElement.lang === "zh-Hans";
const canvas = document.querySelector<HTMLCanvasElement>("#game")!;
const loading = document.querySelector<HTMLParagraphElement>("#loading")!;

async function loadGame(): Promise<void> {
  const executable = new URL(import.meta.env.BASE_URL + "game/static-roulette", location.href).href;
  const script = document.createElement("script");
  script.src = executable + ".js";
  await new Promise<void>((resolve, reject) => {
    script.onload = () => resolve();
    script.onerror = () => reject(new Error("Godot web export could not be loaded"));
    document.head.append(script);
  });
  await new window.Engine().startGame({
    executable, mainPack: executable + ".pck", canvas, locale: chinese ? "zh_CN" : "en",
  });
  canvas.focus();
}

loadGame().then(() => loading.remove()).catch((error: unknown) => {
  console.error(error);
  loading.textContent = chinese ? "无法接通监听室。请重新载入。" : "The room is silent. Reload to try again.";
});
