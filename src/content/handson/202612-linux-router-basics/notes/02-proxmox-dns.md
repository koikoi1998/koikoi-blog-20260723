---
title: "補足：Proxmox ホストで名前解決できなかった理由"
description: "curl: (6) Could not resolve host の原因と、Linux が名前を IP に変換する仕組み、DNS の設定で気をつけること"
kind: note
order: 2
tags: [dns, linux, proxmox, troubleshooting]
pubDate: 2026-12-10
updatedDate: 2026-12-16
---

> 実施中に浮かんだ疑問：`curl -fsSLO https://raw.githubusercontent.com/...` で `curl: (6) Could not resolve host: raw.githubusercontent.com` が発生。`/etc/resolv.conf` を見ると DNS サーバーが指定されていなかったので、Web 画面の「システム → DNS」で DNS サーバーを設定したら解決した。

## 結論

- 原因は、メモのとおり **Proxmox ホストに DNS サーバーが設定されていなかった**ことです。切り分けも直し方も正解です。
- Proxmox のホストは DHCP を使わず、IP も DNS も**インストール時に入力した値で固定**です。DNS は Web 画面の「システム → DNS」で管理していて、そこに書いた値が `/etc/resolv.conf` にそのまま書き込まれます。インストール時に空にした、あとからネットワークを変えた、などで設定が無いままになることがあります。
- `curl: (6)` は「名前を IP に変換できなかった」というエラーで、**まだ通信先に1パケットも送っていません**。ハンズオン本編の Step 1 の「送信すらされない」と同じ種類の失敗です。

## Linux が名前を IP に変換する流れ

```mermaid
flowchart LR
  APP[curl などのアプリ] --> NSS["/etc/nsswitch.conf<br>hosts: files dns"]
  NSS -->|1. files| HOSTS["/etc/hosts"]
  NSS -->|2. dns| RESOLV["/etc/resolv.conf の<br>nameserver に問い合わせ"]
```

- アプリは名前を自分で解決せず、OS に頼みます。具体的には、**glibc**（GNU C Library）という、ほぼすべての Linux のプログラムが使っている共通の部品の中の `getaddrinfo()` という関数を呼びます。glibc は、ファイルを開く・メモリを確保する・名前を IP に変換するといった基本的な処理をまとめたライブラリで、Windows で言うと、アプリが共通で使う `kernel32.dll` や `ws2_32.dll` などのシステム DLL に当たります。curl も ping も ssh も、名前を引くときは同じ glibc の関数を使うので、名前の引き方はどのアプリでも同じになります。
- glibc は `/etc/nsswitch.conf` の `hosts:` 行の順に調べます。通常は `files dns` で、まず `/etc/hosts`、見つからなければ `/etc/resolv.conf` に書かれた DNS サーバーに問い合わせます。
- 今回は `/etc/resolv.conf` に `nameserver` が1行も無かったので、問い合わせ先が無く失敗しました。

### 確認には `getent hosts` を使う

| コマンド | 調べ方 |
|---|---|
| `getent hosts <名前>` | アプリと同じ順番（/etc/hosts → DNS）で調べる。**アプリから見えている結果そのもの** |
| `dig` / `nslookup` | DNS サーバーに直接問い合わせる。`/etc/hosts` は見ない |

「`nslookup` では引けるのにアプリはつながらない」「その逆」は、`/etc/hosts` に古い値が書かれているときによく起きます。Windows も同じで、`nslookup` は hosts ファイルを見ませんが、`Resolve-DnsName` や `ping` は見ます。

### 「名前の問題」か「通信の問題」かを分ける

```bash
ping -c 2 8.8.8.8                        # IP で外に出られるか（通信の問題か）
getent hosts raw.githubusercontent.com   # 名前を引けるか（名前解決の問題か）
```

IP への ping は通るのに名前が引けなければ DNS の問題、IP への ping も通らなければ、ゲートウェイや経路の問題です。curl のエラー番号でも区別できます（`(6)` は名前解決の失敗、`(7)` は接続の失敗、`(28)` はタイムアウト）。

## 設定した値について

設定後の `/etc/resolv.conf` は次のようになっているはずです。

```
search localdomain
nameserver ＜ホームルーターのIP＞
nameserver 8.8.8.8
```

- **nameserver 1つ目（ホームルーター）**：家庭用ルーターは DNS の問い合わせを受け取り、プロバイダの DNS サーバーに中継しています（DNS プロキシ）。
- **nameserver 2つ目（8.8.8.8）**：1つ目が応答しないとき（既定で5秒待ってから）だけ使われます。「1つ目で見つからなかったら2つ目に聞く」ではありません。1つ目が「その名前は存在しない」と答えたら、そこで終わりです。
- **search localdomain**：`server1` のようにドメインの無い名前を引くとき、`server1.localdomain` として問い合わせます。

### 業務の Windows サーバーで気をつけること

Active Directory のドメインに参加しているサーバーで、DNS の2つ目に 8.8.8.8 のような外部の DNS を設定するのは**避けます**。1つ目（ドメインコントローラー）が一時的に応答しないと 8.8.8.8 に問い合わせが行き、社内のドメイン名が引けなくなります。しかも1つ目が復旧するまでその状態が続くため、「ときどきドメインにログオンできない」「GPO が当たったり当たらなかったりする」といった、再現しにくい障害になります。今回のように家庭内の Proxmox で予備に 8.8.8.8 を入れるのは問題ありません。

## VM への影響

- **DHCP の VM（lab-router の外側など）**：ホームルーターから DNS サーバーも一緒に配られるので、ホストの設定とは関係ありません。
- **cloud-init で IP を固定した VM（lab-client-a / b）**：VM の設定で DNS サーバーを指定しないと、**Proxmox ホストの DNS 設定がそのまま渡されます**。今回の修正で、クローンする VM にも正しい DNS が入るようになりました。

## ハンズオン環境で確かめるには

```bash
cat /etc/resolv.conf                     # [Proxmox ホスト] 設定した DNS サーバーが入っている
getent hosts raw.githubusercontent.com   # [Proxmox ホスト] IP アドレスが表示される
qm cloudinit dump 912 network            # [Proxmox ホスト] 準備3の後に実行。クライアント A に渡される DNS（type: nameserver の address）を確認
```
