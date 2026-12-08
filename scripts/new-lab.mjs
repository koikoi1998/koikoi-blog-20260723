// 使い方: npm run new -- <lab-id> "<タイトル>"
//   例:   npm run new -- 202612-nginx-reverse-proxy "nginxでリバースプロキシを組む"
// src/content/handson/<lab-id>/ に index.md と _memo.md を、envs/<lab-id>/ に README.md を作る。
import fs from "node:fs";
import path from "node:path";

const [labId, title] = process.argv.slice(2);
if (!labId || !title || !/^\d{6}-[a-z0-9-]+$/.test(labId)) {
  console.error('使い方: npm run new -- <YYYYMM-slug> "<タイトル>"');
  process.exit(1);
}

const root = path.resolve(import.meta.dirname, "..");
const contentDir = path.join(root, "src/content/handson", labId);
const envDir = path.join(root, "envs", labId);
if (fs.existsSync(contentDir)) {
  console.error(`すでに存在します: ${contentDir}`);
  process.exit(1);
}

const date = new Date().toLocaleDateString("sv-SE", { timeZone: "Asia/Tokyo" });
const fill = (name) =>
  fs
    .readFileSync(path.join(root, "templates", name), "utf8")
    .replaceAll("{{LAB_ID}}", labId)
    .replaceAll("{{TITLE}}", title)
    .replaceAll("{{DATE}}", date);

fs.mkdirSync(contentDir, { recursive: true });
fs.mkdirSync(envDir, { recursive: true });
fs.writeFileSync(path.join(contentDir, "index.md"), fill("handson.md"));
fs.writeFileSync(path.join(contentDir, "_memo.md"), fill("_memo.md"));
fs.writeFileSync(path.join(envDir, "README.md"), fill("env-README.md"));

console.log(`作成しました:\n  ${path.relative(root, contentDir)}/index.md\n  ${path.relative(root, contentDir)}/_memo.md\n  ${path.relative(root, envDir)}/README.md`);
