---
title: "まとめ：STP と EtherChannel"
description: "スイッチ3台を冗長につなぎ、STP の結果を読み、LACP で束ねた。ping では見つからない冗長化の問題を3つ直した。わかったこと、つまずいたところと復習カード"
kind: summary
tags: [network, cisco, stp, etherchannel, lacp, troubleshooting, cml]
pubDate: 2026-12-22
---

## 何をやったか

| Step | やったこと | 結果 |
|---|---|---|
| 1 | 初期値のまま、`show spanning-tree vlan 10` を3台で読む | 優先順位はすべて 32778。MAC アドレスが一番小さい SW1 がルートになり、SW2 と SW3 の `E0/1` が `Altn BLK` だった。理由も予想どおり |
| 2 | VLAN 10 は SW1、VLAN 20 は SW2 をルートにし、使っているリンクを切る | （記録なし） |
| 3 | PC 用のポートに PortFast と BPDU Guard を設定する | （記録なし） |
| 4 | SW1 と SW2 の間の2本を LACP で束ねる | （記録なし） |
| 5 | 「ping は通っている」ネットワークから、設計と違う所を3つ探して直す | 3つとも自力で直せた |

## 学んだこと

- **STP は、Bridge ID（優先順位＋MAC アドレス）が一番小さいスイッチを中心にする。** 優先順位を決めないと、MAC アドレスの小ささだけで決まり、性能とは関係ないスイッチが中心になることがあります。
- **止められたポートも、リンクは up のまま。** `show ip interface brief` では気づけず、`show spanning-tree` の `Altn BLK` で見ます。
- **LACP は、両側が合意できたときだけ束ねる。** 片側だけ設定すると、その側のポートは `s`（停止）になります。
- **err-disabled は、スイッチが異常を見つけて自分で止めた状態。** 原因を取り除いてから `shutdown` → `no shutdown` で開け直します。
- **冗長化は、壊れていても ping では見つからない。** 構築後の試験では、予備が待機していることと、切って切り替わることまで確かめます。

## 切り分けの記録

| 問題 | 気づいたきっかけ | 原因 | 直し方 |
|---|---|---|---|
| VLAN 20 のルートが SW2 ではない | `show spanning-tree vlan 20` で SW3 がルート | SW3 に `spanning-tree vlan 20 priority 0` | SW3 の優先順位を SW2 より大きくした（`no spanning-tree vlan 20 priority` で初期値に戻すと、余計な設定が残らない） |
| 2本のうち1本しか束ねられていない | SW2 の `show etherchannel summary` で、Po1 のメンバーが E0/0 だけ | SW2 の E0/1 に `channel-group` が無い | E0/1 を `channel-group 1 mode active` に加えた |
| SW3 と SW1 がつながっていない | `show ip interface brief` で E0/0 が down。`no shutdown` でも直らない | 上りのポートに BPDU Guard。SW1 から届いた BPDU で err-disabled | `show interfaces status err-disabled` で理由を確かめ、BPDU Guard を外して `shutdown` → `no shutdown` |

最初の ping が × だったのは、ラボの問題ではなく、宛先の IP を打ち間違えていた可能性が高いものでした。

## つまずいたところと原因

| つまずき | 原因・わかったこと |
|---|---|
| CML の画面ではケーブルがつながっているのに、ポートが down のまま | 物理的には正常で、スイッチが論理的に閉じていた（err-disabled）。`show interfaces status` の Status が `err-disabled` になる |
| BPDU Guard を外しても、ポートが up しなかった | err-disabled は、原因を取り除いても自動では開かない。人が開け直すまで止まったまま |
| 「コアスイッチ」のコアの意味がわからなかった | ネットワークの中心で、スイッチどうしをつなぐ層。端末をつなぐのはアクセススイッチ |
| ESXi とスイッチの LACP の問いで、「サーバーも LACP にする」と答えた | 揃える必要があるのは正しい。ただし ESXi の標準の仮想スイッチは LACP に対応していないので、多くの場合はスイッチ側で束ねないように頼む |

考えてみる問いは、1〜3問目が ◯、4問目が △ でした。3問目（会議室のループ）は、BPDU を通さない安価なスイッチでは BPDU Guard が効かないので、ストームコントロールなどと重ねることを補いました。

## 補足で深掘りしたこと

- **コアスイッチの意味と、現場でよく使う言葉**：3層構成、上位・下位、L3 スイッチ、スタック、vPC・MLAG（[01](/handson/202612-stp-etherchannel/notes/01-core-switch)）
- **err-disabled が no shutdown で戻らない理由**と、主な原因、自動で開く設定（[02](/handson/202612-stp-etherchannel/notes/02-err-disabled)）
- **考えてみる問いの答え合わせ**：迂回路、LACP のモード、会議室のループ、ESXi と LACP（[03](/handson/202612-stp-etherchannel/notes/03-questions-review)）

## 次に学ぶとよいこと

- ルーターを3台にし、サブネットを自分で設計して、スタティックルートと予備の経路を作る。
- 切り替わりの試験を、ping の結果だけでなく、経路の表と実際の通り道（traceroute）で確かめる。

## 復習カード

[Anki 用のファイル（.apkg）をダウンロード](/anki/202612-stp-etherchannel.apkg)

| 問い | 答え |
|---|---|
| Cisco スイッチ3台を三角形につないだ。STP の優先順位がすべて初期値（32768）のとき、ルートブリッジはどう決まる？ | Bridge ID（優先順位＋MAC アドレス）が一番小さいスイッチ。優先順位が同じなら MAC アドレスが一番小さいスイッチになり、性能や設置場所とは関係ない |
| Cisco スイッチの `show spanning-tree vlan 10` で、ポートの Role に出る `Root`・`Desg`・`Altn` はそれぞれ何？ | Root はルートブリッジへ一番近いポート、Desg はそのケーブルでデータを流す側、Altn はルートへの予備の道で、普段は BLK（ブロック）にしてある |
| Cisco スイッチ（Rapid PVST+）で、VLAN 10 のルートを SW1、故障時の控えを SW2 にするコマンドは？ | SW1 で `spanning-tree vlan 10 priority 4096`、SW2 で `spanning-tree vlan 10 priority 8192`。小さいほどルートになりやすく、4096 の倍数で指定する |
| Cisco スイッチで、PC 用のポートに `spanning-tree portfast` と `spanning-tree bpduguard enable` を付ける理由は？ スイッチどうしのポートに付けるとどうなる？ | PortFast はループの確認を待たずにすぐ通信させる（DHCP や PXE の失敗を防ぐ）。BPDU Guard はスイッチがつながれたら止める。スイッチどうしのポートに付けると、正常な BPDU で err-disabled になる |
| Cisco スイッチのポートが down で、`no shutdown` しても直らない。ケーブルは正常につながっている。確認するコマンドと直す順番は？ | `show interfaces status err-disabled` で止まった理由（bpduguard など）を見る。原因を取り除いてから、`shutdown` → `no shutdown` で開け直す |
| Cisco スイッチで、2本のポート（E0/0・E0/1）を LACP で Port-channel1 に束ねるコマンドは？ | `interface Port-channel1` にトランクを設定し、`interface range Ethernet0/0 - 1` で `channel-group 1 mode active`。相手側も同じように設定する |
| Cisco スイッチの `show etherchannel summary` で、メンバーのポートの横に `(P)` と `(s)` が出た。それぞれどういう状態？ | P は束ねられている（正常）。s は停止中で、相手から LACP の返事が無い。相手側の `channel-group` の設定漏れなどを疑う |
| LACP の channel-group のモードで、active と passive の組み合わせのうち、束ねられないのはどれ？ | passive と passive。どちらも相手からの呼びかけを待つだけなので、交渉が始まらない。現場では両側とも active にしておくのが無難 |
| 冗長構成のスイッチで、予備のリンクが壊れていても気づきにくいのはなぜ？ 構築後の試験で何を確かめる？ | 通信は残りのリンクで流れるので ping は通る。予備が待機していること（Altn・束のメンバーが P）と、実際にリンクを切って切り替わることまで確かめる |
| ESXi のホスト（標準の仮想スイッチ、チーミングは初期値）を NIC 2本でつなぐ。ネットワーク担当者から「スイッチ側は LACP で束ねた」と言われた。どう返事する？ | 標準の仮想スイッチは LACP に対応していないので、束ねずに2本とも普通のトランクポートにしてもらう。LACP を使えるのは分散仮想スイッチ（vDS）で設定した場合だけ |
