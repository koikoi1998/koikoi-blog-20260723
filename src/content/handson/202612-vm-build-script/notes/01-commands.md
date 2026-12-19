---
title: "補足：押さえておくコマンド（qm・pvesm・grep -A ほか）"
description: "qm は何の略で、どこまで覚えればよいか。grep -A の読み方と、今回のスクリプトで使った bash の書き方"
kind: note
order: 1
tags: [proxmox, qm, grep, bash]
pubDate: 2026-12-19
---

> 実施中に浮かんだ疑問：qm コマンドとは何か。Proxmox 専用のコマンドなのか、何の略なのか。`grep -A4 "^dir: local" /etc/pve/storage.cfg` の使い方も知りたい。

## 結論

- **qm は「QEMU/KVM Virtual Machine Manager」の略**で、Proxmox VE だけにあるコマンドです。Proxmox の VM（QEMU/KVM で動く仮想マシン）を作る・設定する・動かす・消す、のすべてができます。Web 画面でできる VM の操作は、ほぼすべて qm でもできます。
- 覚えるのは**オプションではなく形**です。`qm <やること> <VMID> [オプション]` という形と、よく使う「やること」（下の表）だけを覚え、オプションは `qm help <やること>` で調べます。
- `grep -A4 "^dir: local" ファイル` は、「`dir: local` で**始まる**行と、その**後ろ（After）4行**を表示する」という意味です。設定ファイルの中から、ある項目のかたまりだけを抜き出すときの定番の書き方です。

## qm：Proxmox の VM を操作する

Proxmox には、扱うものごとにコマンドがあります。名前の意味を知っておくと、どれを使えばよいか迷いません。

| コマンド | 略 | 扱うもの |
|---|---|---|
| `qm` | QEMU/KVM virtual Machine manager | VM |
| `pct` | Proxmox Container Toolkit | コンテナ（LXC） |
| `pvesm` | Proxmox VE Storage Manager | ストレージ |
| `pvesh` | Proxmox VE API SHell | Proxmox の API 全体（Web 画面が使っているものと同じ） |

qm で覚えておく「やること」は次のとおりです。今回のハンズオンで使ったものがほとんどです。

| やること | 意味 |
|---|---|
| `qm list` | VM の一覧 |
| `qm status <VMID>` | 動いているか止まっているか |
| `qm config <VMID>` | VM の設定を表示 |
| `qm start` / `qm shutdown` / `qm stop` / `qm reboot` | 起動 / OS に停止を頼む / 電源を切る / 再起動 |
| `qm clone <元> <新>` | VM（テンプレート）を複製 |
| `qm set <VMID> --項目 値` | 設定を変える |
| `qm destroy <VMID>` | 削除 |
| `qm template <VMID>` | テンプレートにする |
| `qm cloudinit dump <VMID> user` | VM に渡す cloud-init の設定を表示 |

```bash
# qm でできることの一覧
qm help
# qm set で使えるオプションの説明（長いので less で読む。q で終了）
qm help set --verbose | less
# 説明書を読む
man qm
```

`qm set` のオプション名（`--net0`、`--ipconfig0` など）は、`qm config` の表示や `/etc/pve/qemu-server/<VMID>.conf` の項目名と同じです。**Web 画面で VM を作ってから `qm config` で見る**と、Web 画面の操作がどのオプションに当たるかがわかります。

他の基盤では、次のものが qm に当たります。

| 基盤 | VM を操作するコマンド |
|---|---|
| VMware ESXi | `vim-cmd vmsvc/...`（ESXi の Shell）、PowerCLI（`Get-VM`・`New-VM` など） |
| Hyper-V | PowerShell の Hyper-V モジュール（`Get-VM`・`New-VM`・`Set-VM` など） |
| Nutanix AHV | `acli vm.list`・`acli vm.create` など |

## grep -A4 "^dir: local" の読み方

```bash
# "dir: local" で始まる行と、その後ろ4行を表示する
grep -A4 "^dir: local" /etc/pve/storage.cfg
```

| 部分 | 意味 |
|---|---|
| `-A4` | 見つかった行の**後ろ（After）**4行も表示する。`-B4` なら前（Before）、`-C4` なら前後（Context） |
| `"^dir: local"` | `^` は「行の先頭」。`dir: local` で**始まる**行だけに一致する（行の途中にある `dir: local` には一致しない） |

`/etc/pve/storage.cfg` は、ストレージごとに「`種類: 名前`」の行から始まり、その下に字下げした設定が続き、空行で次のストレージに区切られる形になっています。

```
dir: local                ← 一致した行
        path /var/lib/vz  ← 後ろ1行目
        content iso,vztmpl,backup  ← 2行目
                          ← 3行目（空行）
lvmthin: local-lvm        ← 4行目（次のストレージの見出し）
```

local の設定は3行しかないので、4行目には次のストレージ（local-lvm）の見出しまで表示されていました。**後ろに何行あるかわからないときは、多めに指定して、必要なところだけ読む**のが実用的です。

`-A`・`-B` は、ログを調べるときにもよく使います。

```bash
# エラーの行と、その前後3行（エラーの直前に何が起きていたか）を表示する
sudo grep -C3 -i error /var/log/cloud-init.log
```

## 今回のスクリプトで使った bash の書き方

コマンドではありませんが、スクリプトを自分で書くときに必ず使うものです。

| 書き方 | 意味 |
|---|---|
| `cat > ファイル <<'EOF'` 〜 `EOF` | 次の行から `EOF` の行までを、そのままファイルに書く（ヒアドキュメント）。`'EOF'` と引用符で囲むと `$変数` はそのまま書かれ、`EOF` だけなら値に置き換わる |
| `read -rsp 'パスワード: ' PW` | 画面に表示せずに（`-s`）入力を受け取り、変数 `PW` に入れる。`-p` は入力欄の前に出す文字、`-r` は `\` をそのまま扱う |
| `bash -n ファイル` | 実行せずに、文法の誤りだけを確かめる |
| `time コマンド` | コマンドにかかった時間を表示する（`real` が実際の経過時間） |
| `変数=$(コマンド)` | コマンドの出力を変数に入れる（`PUBKEY=$(cat /root/lab_ed25519.pub)`） |
