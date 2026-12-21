import { defineConfig, minimal2023Preset } from "@vite-pwa/assets-generator/config";
export default defineConfig({
  preset: {
    ...minimal2023Preset,
    maskable: { ...minimal2023Preset.maskable, resizeOptions: { background: "#FFF8F1" } },
    apple: { ...minimal2023Preset.apple, resizeOptions: { background: "#FFF8F1" } },
  },
  images: ["public/owl.svg"],
});
