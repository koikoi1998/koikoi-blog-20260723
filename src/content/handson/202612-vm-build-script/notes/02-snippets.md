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
- 種類の区別は**拡張子ではなくフォルダ**です（スニペットは `snippets/` フォルダ）。`content` は「Proxmox がその用途に使ってよいか」の許可で、ファイルを置くこと自体を止める仕組みではありません。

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

### 拡張子で判断しているのか

**拡張子ではなく、主に「フォルダ」で区別しています。** ディレクトリ型のストレージ（`local` など）では、種類ごとに置き場所のフォルダが決まっています。

| content の値 | `local` での置き場所 | そのフォルダで一覧に出るもの |
|---|---|---|
| `iso` | `/var/lib/vz/template/iso/` | `.iso`・`.img` のファイル |
| `vztmpl` | `/var/lib/vz/template/cache/` | `.tar.gz`・`.tar.zst` などのファイル |
| `backup` | `/var/lib/vz/dump/` | `vzdump-` で始まるバックアップファイル |
| `images` | `/var/lib/vz/images/<VMID>/` | VM のディスク（`.qcow2`・`.raw` など） |
| `snippets` | `/var/lib/vz/snippets/` | **どんなファイルでも**（拡張子は問わない） |

- Proxmox は、スニペットを探すときは `snippets/` フォルダを、ISO を探すときは `template/iso/` フォルダを見ます。フォルダの中では、ISO のように**拡張子で絞り込む種類もあります**（`template/iso/` に `.txt` を置いても、ISO の一覧には出ません）。スニペットは拡張子で絞り込まないので、`.yaml` でも `.sh` でも置けます。
- `content` の設定は「Proxmox が、このストレージをその用途に使ってよいか」の許可です。Web 画面でアップロードできるか、VM の設定から `local:snippets/xxx.yaml` のように参照できるかが、これで決まります。許可されていない用途で参照すると、`storage 'local' does not support content type 'snippets'` のようなエラーになります。
- **ファイルを置くこと自体を止める仕組みではありません。** root なら、Shell から `/var/lib/vz/snippets/` にいつでもファイルを置けます。置けても、`content` に `snippets` が無ければ Proxmox が使わない、ということです。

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
