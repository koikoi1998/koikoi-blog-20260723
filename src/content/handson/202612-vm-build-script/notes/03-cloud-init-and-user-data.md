---
title: "補足：cloud-init と user-data の違い"
description: "cloud-init はプログラム、user-data はそのプログラムへの指示書。Windows のセットアップと応答ファイルの関係と同じ"
kind: note
order: 3
tags: [cloud-init, proxmox, windows, sysprep]
pubDate: 2026-12-19
---

> 実施中に浮かんだ疑問：user-data と cloud-init の違いがあまりわかっていないかもしれない。

## 結論

- **cloud-init は、VM の中で動く「プログラム」**です。Ubuntu のクラウドイメージに最初から入っていて、初回起動時に動きます。
- **user-data は、そのプログラムに渡す「指示書」（ファイル）**です。「このユーザーを作る」「このファイルを書く」「このコマンドを実行する」といった内容を書きます。
- Windows で言えば、**cloud-init が Windows のセットアップ（sysprep 後の初回起動時の処理）、user-data が応答ファイル（unattend.xml）**に当たります。

| | 実行する側（プログラム） | 指示書（ファイル） |
|---|---|---|
| Linux | cloud-init | user-data（ほかに network-config・meta-data） |
| Windows | Windows のセットアップ（sysprep で一般化したイメージの初回起動） | 応答ファイル（unattend.xml） |

## 指示書は3種類（＋1）

cloud-init が読む指示書は、user-data だけではありません。

| ファイル | 中身 | 今回の Proxmox での作られ方 |
|---|---|---|
| **user-data** | ユーザー・パスワード・鍵・パッケージ・書くファイル・実行するコマンド | `--ciuser` などから Proxmox が作る。`--cicustom user=` なら自分のファイル |
| **network-config** | NIC ごとの IP・ゲートウェイ・DNS | `--ipconfig0` などから Proxmox が作る |
| **meta-data** | この VM の ID（instance-id） | Proxmox が、user-data と network-config の中身から計算して作る |
| vendor-data | 基盤の提供者が入れる追加の指示（user-data と同じ書き方） | `--cicustom vendor=` で自分のファイルを渡せる |

Proxmox の Web 画面の「Cloud-Init」タブも、`--ciuser` などのオプションも、**最終的にはこれらのファイルを作るための入力**です。Proxmox がファイルを作り、仮想 CD-ROM に入れて VM に渡し、VM の中の cloud-init がそれを読んで実行します。

```mermaid
flowchart LR
  subgraph PVE[Proxmox]
    O["VM の設定<br>--ciuser / --sshkeys<br>--ipconfig0<br>--cicustom"] --> F["指示書<br>user-data<br>network-config<br>meta-data"]
  end
  F -->|仮想 CD-ROM| C
  subgraph VM[VM の中]
    C[cloud-init<br>（プログラム）] --> R["ユーザー作成<br>IP 設定<br>ファイル書き込み<br>コマンド実行"]
  end
```

## 「cloud-init で設定する」という言い方

現場では「cloud-init で設定する」「cloud-init に書く」と言うことがよくあります。この「cloud-init」は、ほとんどの場合 **user-data（指示書）のこと**を指しています。プログラムと指示書をまとめて呼んでいるだけなので、文脈で読み分けます。

- 「cloud-init が動いていない」→ プログラムの問題（`cloud-init status --long`、`/var/log/cloud-init.log` を見る）
- 「cloud-init の書き方が間違っている」→ 指示書の問題（YAML の文法、項目名の誤り）

## ハンズオン環境で確かめるには

**lab-router**

```bash
# プログラムとしての cloud-init：最後まで動いたか、どの指示書をどこから読んだか
cloud-init status --long
# 受け取った指示書（user-data）を表示する
sudo cloud-init query userdata
```
