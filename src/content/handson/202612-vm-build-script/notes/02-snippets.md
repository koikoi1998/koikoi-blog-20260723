---
title: "補足：snippets とは何か"
description: "Proxmox の「スニペット」が何のためのもので、なぜストレージで有効にする必要があったのか"
kind: note
order: 2
tags: [proxmox, storage, cloud-init]
pubDate: 2026-12-19
---

> 実施中に浮かんだ疑問：snippets とは何か。

## 結論

- **snippets（スニペット）は、VM の設定から参照する「小さなテキストファイル」の置き場所**です。英語の snippet は「断片・切れ端」という意味です。
- Proxmox では主に2つの用途に使います。**cloud-init の設定ファイル**（今回の `--cicustom`）と、**フックスクリプト**（VM の起動・停止のときに自動で実行するスクリプト）です。
- Proxmox のストレージは、置いてよいものの種類（ISO イメージ・バックアップ・VM のディスク・スニペットなど）をストレージごとに決めています。`local` は最初は ISO・コンテナのテンプレート・バックアップだけが許可されていたので、スニペットを追加しました。ファイルの実体は `/var/lib/vz/snippets/` に置かれます。

## ストレージの「内容（content）」

Proxmox は、ストレージごとに「何を置いてよいか」を `content` で決めています。

| content の値 | Web 画面の表示 | 置かれるもの |
|---|---|---|
| `iso` | ISO イメージ | OS のインストール用 ISO |
| `vztmpl` | コンテナテンプレート | LXC コンテナの元になるイメージ |
| `backup` | VZDump バックアップファイル | VM・コンテナのバックアップ |
| `images` | ディスクイメージ | VM のディスク |
| `rootdir` | コンテナ | コンテナのディスク |
| `snippets` | スニペット | cloud-init の設定ファイル、フックスクリプト |

Proxmox が VM の設定に書かれた `local:snippets/xxx.yaml` を見ると、「ストレージ `local` の、スニペットの場所にある `xxx.yaml`」と解釈して、`/var/lib/vz/snippets/xxx.yaml` を読みます。`content` に `snippets` が無いと、この参照ができません。

## どのストレージに置けるか

スニペットは**ファイルとして置ける種類のストレージ**（ディレクトリ・NFS・CIFS・CephFS など）にしか置けません。`local-lvm`（LVM-Thin）はディスクを丸ごと切り出す方式なので、ファイルは置けません。

## 職場のクラスターで使うときの注意

Proxmox を複数台のクラスターで使っている場合、VM は別のノード（ホスト）で起動することがあります。スニペットを各ノードの `local` に置くと、**そのファイルがあるノードでしか VM を起動できません**（移行先のノードにファイルが無いため）。クラスターでは、NFS などの**全ノードから見える共有ストレージ**にスニペットを置くのが定石です。

## ハンズオン環境で確かめるには

**Proxmox の Shell**

```bash
# スニペットを置けるストレージの一覧
pvesm status --content snippets
# local に置かれているスニペットの一覧（Proxmox からの見え方）
pvesm list local --content snippets
# 実際のファイル
ls -l /var/lib/vz/snippets/
```
