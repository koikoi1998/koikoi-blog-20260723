---
title: "補足：IOS の traceroute や ping を止める Ctrl+Shift+6"
description: "IOS では Ctrl+C ではなく、エスケープシーケンス（Ctrl+Shift+6）で中断する。止まらなくなる原因と、待たずに済む書き方"
kind: note
order: 2
tags: [cisco, ios, traceroute]
pubDate: 2026-12-24
---

> 実施中に浮かんだ疑問：R1 で traceroute を実行したとき、Ctrl+C で止められなかった。調べて Ctrl+Shift+6 で止められたが、これは何か。

## 結論

- IOS で実行中のコマンドを止めるキーは **Ctrl+Shift+6**（Ctrl と `^` のキー）です。これを**エスケープシーケンス**と呼びます。ping や traceroute を実行すると、最初に `Type escape sequence to abort.` と表示されるのは、このキーのことです。
- Ctrl+C は、IOS では設定モードを抜けるキー（`end` と同じ）として扱われ、ping や traceroute は止まりません。
- 止まらなくなるのは、**途中のルーターや宛先が返事をしない**ためです。今回止まらなかったのは `traceroute 10.10.1.0` で、10.10.1.0 は LAN-B の**ネットワークアドレス**（どの機器の IP でもない）なので、誰も返事をしませんでした。返事が無いと、1段ごとに数秒待ち、最大30段まで試すので、何分もかかります。

## 待たずに済む書き方

```
! 名前を引かずに、最大5段まで、1回あたり1秒だけ待って調べる
traceroute 10.10.1.100 source Ethernet0/0 numeric timeout 1 ttl 1 5
```

| オプション | 意味 |
|---|---|
| `numeric` | IP から名前を引かない（DNS の問い合わせで待たない） |
| `timeout 1` | 1回の返事を待つ秒数 |
| `ttl 1 5` | 1段目から5段目まで調べる |

`*  *  *` が続いたら、その段で止まっているので、Ctrl+Shift+6 で止めて構いません。**最後に返事があった段の次のルーター**が、調べる場所です。

## 似ているキー

| キー | 使う場面 |
|---|---|
| Ctrl+Shift+6 | 実行中の ping・traceroute を止める。打ち間違えたホスト名の名前解決を止める |
| Ctrl+Shift+6 のあと `x` | Telnet や SSH で別の機器に入っているときに、元の機器に一時的に戻る |
| Ctrl+Z | 設定モードから特権モードに戻る（`end` と同じ） |
| Ctrl+] | CML のコンソールから抜ける（CML の機能で、IOS のキーではない） |

ラボの初期設定に `no ip domain lookup` を入れているのは、打ち間違えたコマンドを機器の名前とみなして、DNS に問い合わせて固まるのを防ぐためです。
