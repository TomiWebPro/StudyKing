import { defineConfig } from "astro/config";

export default defineConfig({
  site: "https://automation.tail7a6374.ts.net:9443",
  build: {
    // One small stylesheet is easier to inspect than a dozen <link> tags.
    inlineStylesheets: "always",
  },
});
