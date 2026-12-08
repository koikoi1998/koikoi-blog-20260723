import { defineCollection, z } from "astro:content";
import { glob } from "astro/loaders";

/**
 * 1ハンズオン = src/content/handson/<lab-id>/ フォルダ1つ。
 *   index.md        … ハンズオン記事 (kind: handson)
 *   notes/NN-*.md   … 補足解説 (kind: note)
 *   summary.md      … まとめ (kind: summary)
 *   _memo.md        … 自分用メモ。先頭が "_" のファイルは pattern で除外しているので公開されない。
 */
const handson = defineCollection({
  loader: glob({ pattern: ["**/*.md", "!**/_*.md"], base: "./src/content/handson" }),
  schema: z.object({
    title: z.string(),
    description: z.string(),
    kind: z.enum(["handson", "note", "summary"]),
    // ハンズオン記事(index.md)にだけ付ける進捗
    status: z.enum(["todo", "doing", "done"]).optional(),
    // ハンズオン記事にだけ付ける実施環境
    env: z.array(z.enum(["codespaces", "docker", "proxmox", "aws"])).optional(),
    // 補足解説の並び順(notes/ のファイル名の番号と揃える)
    order: z.number().optional(),
    tags: z.array(z.string()).default([]),
    pubDate: z.coerce.date(),
    updatedDate: z.coerce.date().optional(),
    draft: z.boolean().default(false),
  }),
});

export const collections = { handson };
