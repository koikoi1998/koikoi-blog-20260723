---
title: "補足：ip -br addr と ip addr の使い分け"
description: "短い表示と詳しい表示で何が違い、トラブルのときにどちらの何を見るか"
kind: note
order: 7
tags: [linux, iproute2, troubleshooting]
pubDate: 2026-12-13
---

> 実施メモ（2026-12-13）より：`ip -br addr` と `ip addr` の使い分けがあれば教えてほしい。

## 結論

- **`ip -br addr`**（brief＝短く）：「どの NIC に、どの IP が付いていて、使える状態か」を1行ずつ見るとき。普段の確認はこちら。
- **`ip addr`**：MAC アドレス、MTU、リンクの物理的な状態、DHCP の残り時間などまで見たいとき。**「IP は付いているのに通信できない」ときはこちら**。
- Windows で言うと、`ipconfig` と `ipconfig /all` の関係です。

## 同じ NIC を2つの方法で見る

実施したときの lab-client-a のログから引用します。

```
$ ip -br addr
eth0             UP             192.168.10.10/24 fe80::be24:11ff:feac:b29e/64
```

```
$ ip addr
2: eth0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 qdisc fq_codel state UP group default qlen 1000
    link/ether bc:24:11:ac:b2:9e brd ff:ff:ff:ff:ff:ff
    altname enp0s18
    inet 192.168.10.10/24 brd 192.168.10.255 scope global eth0
       valid_lft forever preferred_lft forever
    inet6 fe80::be24:11ff:feac:b29e/64 scope link
       valid_lft forever preferred_lft forever
```

`ip addr` にしか出ない項目のうち、現場で見るのは次のものです。

| 項目 | 意味 | どんなときに見るか |
|---|---|---|
| `UP` と `LOWER_UP` | `UP` は「OS で有効にしている」、`LOWER_UP` は「ケーブルがつながっていて、リンクが上がっている」 | `UP` なのに `LOWER_UP` が無く `NO-CARRIER` と出ていたら、ケーブル・スイッチ側・仮想スイッチへの接続の問題 |
| `mtu 1500` | 1回に送れるパケットの最大サイズ | VPN やジャンボフレームの環境で、小さい通信は通るのに大きい通信だけ失敗するとき |
| `link/ether` | MAC アドレス | ARP やキャプチャの MAC と見比べるとき、仮想化基盤側の NIC と対応を取るとき |
| `altname` | NIC の別名 | 設定ファイルやログに別の名前で書かれているとき（[補足：NIC の名前が eth0 になる理由](/handson/202612-linux-router-basics/notes/03-nic-names)） |
| `brd` | ブロードキャストアドレス | サブネットマスクの設定ミスを疑うとき |
| `dynamic` と `valid_lft` | DHCP でもらった IP と、リースの残り時間（秒） | lab-router の eth0 は `dynamic ... valid_lft 20926sec` でした。DHCP の IP が突然変わった・消えたとき |

## あわせて覚えておくと便利なもの

```bash
# MAC アドレスとリンクの状態だけを1行ずつ
ip -br link
# IPv4 だけに絞る
ip -4 -br addr
# 送受信のパケット数・エラー・破棄の数（エラーが増えていれば物理層や仮想 NIC の問題を疑う）
ip -s link show eth0
```
