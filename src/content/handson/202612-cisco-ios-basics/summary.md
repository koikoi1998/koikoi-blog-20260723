---
title: "まとめ：Cisco IOS の基本操作"
description: "Linux で作った VLAN の構成を Cisco のルーターとスイッチで作り直し、show コマンドで障害を切り分けた。わかったこと、つまずいたところと復習カード"
kind: summary
tags: [network, cisco, ios, vlan, ssh, troubleshooting, cml]
pubDate: 2026-12-20
---

## 何をやったか

| Step | やったこと | 結果 |
|---|---|---|
| 準備 | Proxmox に CML を入れ、仮想のルーターとスイッチを起動する | AMD の CPU でも問題なく動いた |
| 1 | モードを行き来して、`show` で状態を見る | ユーザーモード・特権モード・設定モードの違いがわかった |
| 2 | VLAN・トランク・サブインターフェースを設定する | PC-A（VLAN 10）と PC-B（VLAN 20）が通信できた |
| 3 | 管理用の IP と SSH を設定し、隣の機器を調べる | スイッチからルーターへ SSH で入り、CDP で配線を確かめた |
| 5 | 3つ同時に仕込まれた障害を切り分ける | 2つは自力で解決。3つ目は原因を正しく突き止めたが、ラボ側の問題で直らなかった |

Step 4（保存していない設定が、再起動で消えることの確認）の操作は、記録に残っていません。

## 学んだこと

- **仕組みは Linux と同じで、違うのは操作だけ。** `tag=10` は `switchport access vlan 10`、eth1.10 は `interface Ethernet0/0.10` と `encapsulation dot1Q 10` に当たります。
- **サブインターフェースは、先に VLAN 番号、次に IP の順で設定する。** `encapsulation dot1Q` の前に IP を付けようとすると、拒否されます。
- **`administratively down` は故障ではなく、設定で止めてある状態。** 単なる `down` なら、ケーブルや相手側を疑います。
- **行きと帰りは別に考える。** 同じネットワークから届き、別のネットワークから届かないなら、相手の機器が返事の送り先を知らない可能性が高いです。
- **設定が表示されていても、使われているとは限らない。** `show ip arp` に別のネットワークの IP が `Incomplete` で出ていたら、ゲートウェイが使われていません。

## 切り分けの記録

| 障害 | たどった道筋 | 原因 |
|---|---|---|
| PC-B がゲートウェイに届かない | `show vlan brief` でアクセスポートは正常 → `show interfaces trunk` で許可 VLAN が `10,99` だけ | トランクの許可漏れ |
| PC-A がゲートウェイに届かない | PC の IP、ルーターの IF と経路は正常 → `show ip interface brief` で E0/1 が `administratively down` | ポートの `shutdown` |
| PC-A から SW1 の管理用 IP だけに届かない | PC-A はルーターの 192.168.99.1 まで届く → R1 と SW1 は互いに届く → SW1 の帰り道を疑う | スイッチに、別のネットワークへの返事の送り先が無い |

症状が重なっていても、**1つ直すごとに表を埋め直す**ことで、残りの原因を1つずつ絞れました。

## つまずいたところと原因

| つまずき | 原因・わかったこと |
|---|---|
| CML の初期設定で、ISO が見つからないと言われた | CML は IDE の CD/DVD ドライブを認識しなかった。SCSI のドライブに付け替えると認識した |
| `ip default-gateway` を設定しても直らなかった | 見立ては正しかった。ルーティングを無効にした仮想スイッチで、この設定が効いていなかった。ルーティングを有効にして `ip route 0.0.0.0 0.0.0.0` を使う構成に直した |
| ルーターの SSH の設定を貼ったら、文字化けして途中で失敗した | 日本語のコメントを IOS のコンソールに貼ったため、設定モードから抜けてしまい、残りのコマンドが拒否された |
| `host key mismatch` で SSH がつながらなくなった | ルーターの鍵を作り直したので、スイッチが覚えていた鍵と合わなくなった。`?` で候補を調べ、`clear ip ssh pubkey server` で解決した |
| 遠隔作業で自分を締め出さない方法が思いつかなかった | 作業前に `reload in 10` を仕掛け、成功したら `reload cancel` してから保存する |

## 補足で深掘りしたこと

- **`ip default-gateway` と `ip route` の使い分け**と、帰り道の調べ方（[01](/handson/202612-cisco-ios-basics/notes/01-default-gateway)）
- **考えてみる問いの答え合わせ**：SVI が落ちる条件、管理用 IP への接続の制限、`reload in`、保存されていない設定の扱い（[02](/handson/202612-cisco-ios-basics/notes/02-questions-review)）

## 次に学ぶとよいこと

- スイッチを3台にして、ループを防ぐ仕組み（STP）と、リンクの束ね方（EtherChannel）を見る。
- 変更したら、**正常を確かめてから保存する**順番を習慣にする。

## 復習カード

[Anki 用のファイル（.apkg）をダウンロード](/anki/202612-cisco-ios-basics.apkg)

| 問い | 答え |
|---|---|
| Cisco IOS で、プロンプトが `R1>`、`R1#`、`R1(config)#` のとき、それぞれ何モード？ 次のモードに進むコマンドは？ | ユーザーモード → `enable` → 特権モード → `configure terminal` → 設定モード。`end` で特権モードに戻る |
| Cisco スイッチの `show ip interface brief` で、ポートが `administratively down` と表示された。単なる `down` と何が違う？ 直すには？ | 設定（`shutdown`）で止めてある状態。故障ではない。止めた理由を確かめてから、IF の設定モードで `no shutdown` する。`down` だけならケーブルや相手側を疑う |
| Cisco スイッチで、VLAN とアクセスポートの対応を見るコマンドと、トランクで許可している VLAN を見るコマンドは？ | `show vlan brief` と `show interfaces trunk`。トランクポートは `show vlan brief` の一覧に出ない |
| Cisco スイッチのトランクで VLAN 10 と 99 を許可している。VLAN 20 を追加するコマンドは？ よくある事故は？ | `switchport trunk allowed vlan add 20`。`add` を忘れると置き換えになり、10 と 99 が止まる。99 が管理用なら SSH も切れる |
| Cisco ルーターで、VLAN 10 用のサブインターフェース（192.168.10.1/24）を作るコマンドを、IF に入るところから順に挙げると？ | `interface Ethernet0/0.10` → `encapsulation dot1Q 10` → `ip address 192.168.10.1 255.255.255.0`。VLAN 番号より先に IP を付けると拒否される。親の IF の `no shutdown` も必要 |
| Cisco スイッチの SVI（`interface Vlan99`）に IP を付けたのに、状態が down のまま。確認することは？ | VLAN 99 が作られているか、VLAN 99 を通すポート（アクセスかトランク）が1つ以上動いているか、SVI 自体が `shutdown` されていないか |
| スイッチの管理用 IP に、同じネットワークのルーターからは ping が通るのに、別のネットワークの PC からは通らない。まず疑うことは？ | スイッチに、別のネットワークへの返事の送り先が設定されていないこと。ルーティングが有効なら `ip route 0.0.0.0 0.0.0.0 <ゲートウェイ>`、無効なら `ip default-gateway <ゲートウェイ>` |
| Cisco IOS の running-config と startup-config の違いは？ 保存するコマンドは？ | running はメモリ上の今動いている設定、startup は起動時に読まれる設定。`copy running-config startup-config`（`write memory`）で保存する。保存しないと再起動で消える |
| 遠隔の Cisco スイッチの設定を SSH で変更する。設定ミスで接続が切れても現地に行かずに済むように、作業の前後で打つコマンドは？ | 作業前に保存して `reload in 10`。変更後は保存せずに確認し、問題なければ `reload cancel` してから保存する。切れた場合は、10分後の再起動で変更前に戻る |
| Cisco IOS で SSH 接続したら `host key mismatch` と出て拒否された。考えられる原因2つと、対処は？ | 相手の鍵が作り直されたか、別の機器にすり替わっている。作り直したと確認できたら、`clear ip ssh pubkey server <相手のIP>` で覚えている鍵を消してつなぎ直す |
