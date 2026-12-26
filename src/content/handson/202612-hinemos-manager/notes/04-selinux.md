---
title: "補足：SELinux とは何か、Hinemos のサーバーでどう無効にするか"
description: "SELinux は、root でもプロセスごとに触れるものを制限する Linux の仕組み。RHEL 9 系では、設定ファイルだけでなく起動オプション selinux=0 で無効にする"
kind: note
order: 4
tags: [hinemos, selinux, linux, security]
pubDate: 2026-12-26
---

> 実施中に浮かんだ疑問：マニュアルに、マネージャーと Web クライアントのサーバーでは SELinux を無効にする必要があるとあった。SELinux とは何か。また、無効にする手順を知りたい。

## 結論

- **SELinux（セキュリティ強化 Linux）は、プロセスごとに「触ってよいファイル・ポート」を決めておき、それ以外を拒否する仕組みです。** 普通の権限（所有者と rwx）に加えて、もう1段の制限をかけます。root で動くプロセスでも、決められた範囲の外は触れません。乗っ取られたプロセスが、ほかのファイルを読んだり書いたりするのを防ぐためのものです。
- RHEL・Oracle Linux では、**最初から有効（Enforcing）**です。Hinemos は SELinux の規則（ポリシー）を用意していないため、有効のままだと動きません。インストーラーは最初に SELinux を確かめ、無効でなければ「Please disable SELinux.」と表示して止まります。
- **RHEL 9 系での無効化の手順は、起動オプションに `selinux=0` を付けて再起動する**、です。

**root で実行する**

```bash
# すべてのカーネルの起動オプションに selinux=0 を付ける
grubby --update-kernel ALL --args selinux=0
# 設定ファイルの値もそろえておく（読む人が混乱しないように）
sed -i 's/^SELINUX=.*/SELINUX=disabled/' /etc/selinux/config
# 再起動する
reboot
```

再起動した後に `getenforce` が `Disabled` を返せば完了です。

- このハンズオンでは、同じことを VM を作るときの初期設定（cloud-init）で自動で行い、1回再起動しています（`envs/202612-hinemos-manager/create.sh`）。

## 設定ファイルの書き換えだけではだめな理由

以前の RHEL（7 まで）では、`/etc/selinux/config` を `SELINUX=disabled` にして再起動するのが一般的な手順でした。RHEL 9 系では、この方法だと**カーネルは SELinux を有効にして起動し、起動の途中で止める**動きになります。Red Hat はこの方法を勧めておらず、起動オプションの `selinux=0` を使うよう案内しています。ネットの古い手順はこの点が違うので、注意が必要です。

| 状態 | 意味 | 確かめ方 |
|---|---|---|
| Enforcing | 有効。規則に反するものを拒否する | `getenforce` |
| Permissive | 規則に反するものを記録だけして、拒否しない | 〃 |
| Disabled | 無効。何もしない | 〃 |

`setenforce 0` で Permissive にはできますが、これは再起動で元に戻ります。また Permissive は「無効」ではないので、Hinemos のインストーラーは止まります。

## 無効にする代わりに考えること

SELinux を無効にすると、守りが1段減ります。その分を、ほかの方法で補います。

- **ファイアウォールで、外から受ける口を必要なものだけにする**（Step 2 で行ったこと。DB の 24001 などは開けない）
- サーバーにログインできる人とアカウントを絞る
- OS と Hinemos の修正を、定期的に当てる

本番の設計書には、「Hinemos の要件のため SELinux を無効にする」と理由を書いておきます。セキュリティの確認で必ず聞かれる項目です。

## ハンズオン環境で確かめる

**hinemos-mgr**

```bash
# SELinux の状態
getenforce
# 起動オプションに selinux=0 が付いているか
grep -o 'selinux=0' /proc/cmdline
```

```
Disabled
selinux=0
```

lab-srv1（SELinux を無効にしていない VM）で `getenforce` を実行すると、`Enforcing` が返ります。
