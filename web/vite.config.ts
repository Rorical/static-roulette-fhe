import { defineConfig } from "vite";

export default defineConfig({
  // The package loads WASM files relative to its own module URL.
  optimizeDeps: { exclude: ["@zama-fhe/relayer-sdk/web"] },
  worker: { format: "es" },
});
