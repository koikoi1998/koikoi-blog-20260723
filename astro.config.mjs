// @ts-check
import { defineConfig } from "astro/config";
import sitemap from "@astrojs/sitemap";
import { remarkMermaid } from "./src/remark-mermaid.mjs";

// https://astro.build/config
export default defineConfig({
  site: "https://koikoi-blog-20260723.vercel.app",
  integrations: [sitemap()],
  markdown: {
    remarkPlugins: [remarkMermaid],
    shikiConfig: {
      excludeLangs: ["mermaid"],
    },
  },
});
