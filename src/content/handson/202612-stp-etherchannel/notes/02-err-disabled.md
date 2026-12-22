---
title: "補足：err-disabled のポートが no shutdown で戻らなかった理由"
description: "スイッチが自分でポートを止める err-disabled の仕組みと、原因の調べ方、正しい復旧の順番"
kind: note
order: 2
tags: [cisco, stp, bpduguard, troubleshooting]
pubDate: 2026-12-22
---

> 実施中に浮かんだ疑問：SW3 の E0/0 が down のままで、`no shutdown` でも直らなかった。CML の画面ではケーブルは正常につながって見えた。調べて `err-disabled` だとわかり、BPDU Guard を外したが、それでも状態は変わらず、`shutdown` → `no shutdown` でようやく up した。なぜこの順番が必要だったのか。

## 結論

- `err-disabled` は、**スイッチが異常を見つけて、自分でポートを止めた状態**です。ケーブルや相手は正常でも、スイッチがポートを閉じているので通信できません。
- 止められたポートは、**原因を取り除いても自動では開きません**。人が `shutdown` → `no shutdown` でポートを開け直すまで、止まったままです（自動で開く設定もあります）。
- 原因を取り除く前に `no shutdown` しても、まだ「止められた」状態のままか、開いてもすぐに同じ理由で止まります。だから**順番は「原因を見つける → 取り除く → `shutdown` → `no shutdown`」**です。今回の最後の手順は、まさに正しい順番でした。
- 原因は `show interfaces status err-disabled` の `Reason` に表示されます。今回は `bpduguard` でした。

## 状態の見分け方

`show ip interface brief` では、どれも `down` に見えます。詳しく見るには、`show interfaces status` を使います。

| `show interfaces status` の Status | 意味 | 直し方 |
|---|---|---|
| `connected` | 正常 | ― |
| `notconnect` | 相手がいない。ケーブル、相手側の停止 | ケーブルや相手を確認する |
| `disabled` | 設定で止めてある（`shutdown`） | 止めた理由を確かめて `no shutdown` |
| `err-disabled` | スイッチが異常を見つけて止めた | 原因を取り除き、`shutdown` → `no shutdown` |

```
SW3#show interfaces status err-disabled

Port      Name               Status       Reason               Err-disabled Vlans
Et0/0     to SW1             err-disabled bpduguard
```

CML の画面でつながって見えたのは正しい観察です。**物理的な接続は正常で、スイッチが論理的に閉じていた**という状況でした。「ケーブルはつながっているのに down」は、`err-disabled` を疑う手がかりになります。

## err-disabled になる主な原因

| Reason | 何が起きたか |
|---|---|
| `bpduguard` | BPDU Guard を付けたポートに、スイッチから BPDU が届いた |
| `psecure-violation` | ポートセキュリティで、許可していない MAC アドレスの端末がつながった |
| `link-flap` | 短い時間に、リンクの up と down を何度も繰り返した（ケーブルや NIC の不良） |
| `udld` | 光ファイバーの片方向だけが通じなくなった |
| `loopback` | ポートから出したフレームが、同じポートに戻ってきた（ループ） |

どれも「**そのまま開けておくと、ネットワーク全体に悪影響が出る**」ときに止める仕組みです。今回の BPDU Guard なら、本来は「端末用のポートにスイッチがつながれた」ことを知らせています。

## 自動で開く設定

一定時間たったら自動で開け直す設定もあります。

```
! 設定モードに入る
configure terminal
! BPDU Guard で止まったポートを、自動で開け直す対象にする
errdisable recovery cause bpduguard
! 止まってから300秒後に開け直す
errdisable recovery interval 300
! 特権モードまで一気に戻る
end
```

ただし、原因が残っていれば、開いた直後にまた止まります。**ログに err-disabled が繰り返し出ていたら、原因が解決していない**というサインです。自動で開くのは、「会議室で一時的にスイッチをつながれた」ような、原因が自然に消えるケース向けです。

## 今回の切り分けで良かったところ

- `no shutdown` で直らなかった時点で、「設定で止めてあるのではない」と判断し、別の原因を調べに行けた。
- `show interfaces status err-disabled` で、**止まった理由まで**確かめてから設定を直した。

`no spanning-tree portfast` も一緒に打っていましたが、この上りポートには元々 PortFast は設定されていなかったので、影響はありません。直す前に `show running-config interface Ethernet0/0` で今の設定を見ておくと、必要なコマンドだけで済みます。
