# koikoi lab notes

自分のスキルアップのための、ハンズオンと学習記録のサイト（Astro + Vercel）。
記事はすべてClaudeが書き、自分はハンズオンを実施してテキスト（.txt）でメモを残す。

> 2026-12-08 に方針を変更し、サイトを作り直した。それまでの記事336本・英語版・クイズ・大学ページは
> git タグ `archive/v1` に残してある（`git checkout archive/v1 -- <パス>` で取り出せる）。

## 運用ルール

- **進行中のハンズオンは1本だけ。** まとめが公開されて `status: done` になるまで、次のハンズオンは作らない。
- 1ハンズオンは60〜90分で、1回で終わる量にする。
- 作ったリソースは、ハンズオンの最後に必ず撤去する（撤去の手順は毎回記事に含める）。

## 1サイクルの流れ

| # | 誰が | やること |
|---|---|---|
| 1 | 自分 | 学びたいテーマを伝える（「〇〇のハンズオンを作って」） |
| 2 | Claude | `npm run new` で枠を作り、ハンズオン記事と環境コード（`envs/<lab-id>/`）を書く |
| 3 | 自分 | ハンズオンを実施し（環境は自宅の Proxmox が基本）、疑問・つまずき・学んだことを .txt に書いてリポジトリ直下に置く（`status: doing` にする） |
| 4 | Claude | メモを `memo/YYYYMMDD.txt` に移し（個人情報・自宅の値は伏せ字にする）、それを元に補足解説（`notes/`）を書く。手順の誤りがあればハンズオン記事も直す |
| 5 | 自分 | 補足を読み（最低限、各記事の冒頭の「結論」だけでもよい）、さらに疑問があれば新しい .txt に書いて4に戻る |
| 6 | Claude | 補足をすべて読んだら「まとめて」。まとめ記事（`summary.md`、最後に復習カード）と `cards.tsv` を書き、`status: done` にする。メモとログは `memo/_history.md` に要点をまとめて削除する |
| 7 | 自分 | `cards.tsv` を Anki に取り込み、移動時間に復習する |

## 次にやりたいハンズオン（候補）

進行中のハンズオンが終わってから、1本ずつ選ぶ。ここは候補を書き留めるだけで、カリキュラムにはしない。

- **VM をスクリプトで作る力を自分のものにする**：GitHub や Claude が無い職場でも、自分でスクリプトを書いて VM を作れるようにする。Web 画面で手作業 → テンプレート化・cloud-init → `qm` コマンド → 自分でスクリプトを書く、の順。職場の検証環境は ESXi と Proxmox、案件では Hyper-V や Nutanix もあるので、どの基盤でも通用する考え方（テンプレート＋作成時の設定の流し込み）を軸にし、その後 Windows のテンプレート（sysprep＋応答ファイル）や ESXi（PowerCLI）に広げるかを検討する。

## フォルダ構成

```
src/content/handson/<lab-id>/   1ハンズオン = 1フォルダ（lab-id は YYYYMM-英小文字スラッグ）
  index.md                      ハンズオン記事
  memo/YYYYMMDD.txt             実施メモ（.md 以外はサイトに公開されない。ただし GitHub 上では見える）
  notes/01-xxx.md               補足解説（必要な数だけ）
  summary.md                    まとめ
envs/<lab-id>/                  ハンズオン環境のコード（docker-compose / Terraform / Proxmox 用スクリプトなど）
templates/                      記事・メモ・環境READMEのひな形
scripts/new-lab.mjs             新しいハンズオンの枠を作るスクリプト
src/pages/                      トップページ（状態ごとの一覧＝サイトマップ）と記事ページ
src/lib/handson.ts              ハンズオン単位にまとめる処理
CLAUDE.md                       Claude が記事を書くときのルール
```

トップページは各ハンズオンの `status`（未着手 / 実施中 / 完了）ごとに、ハンズオン → 補足 → まとめのツリーを自動で表示する。サイトマップを手で更新する必要はない。

## コマンド

```bash
npm install                                         # 初回のみ
npm run new -- 202612-nginx-reverse-proxy "タイトル" # 新しいハンズオンの枠を作る
npm run dev                                         # http://localhost:4321 でプレビュー
npm run build                                       # 本番ビルド（frontmatter の誤りもここで検出される）
```

削除した記事がプレビューに残るときは `rm -rf node_modules/.astro` でキャッシュを消す。

## デプロイ

`main` ブランチに push すると Vercel が自動でデプロイする。
