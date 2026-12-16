// @ts-check
import { defineConfig } from "astro/config";
import sitemap from "@astrojs/sitemap";
import remarkCjkFriendly from "remark-cjk-friendly";
import { remarkMermaid } from "./src/remark-mermaid.mjs";

// https://astro.build/config
export default defineConfig({
  site: "https://koikoi-blog-20260723.vercel.app",
  integrations: [sitemap()],
  markdown: {
    // remarkCjkFriendly: 「」や（）の前後でも **太字** が効くようにする
    remarkPlugins: [remarkCjkFriendly, remarkMermaid],
    shikiConfig: {
      excludeLangs: ["mermaid"],
    },
  },
});
