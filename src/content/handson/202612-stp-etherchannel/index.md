---
title: "STPとEtherChannel：止まらないスイッチのつなぎ方を作る"
description: "スイッチ3台を冗長につなぎ、STP がループを止める様子と切り替わりを見る。リンクを束ね、ping は通るのに冗長化が壊れているネットワークを直す"
kind: handson
series: network
status: done
env: [proxmox]
tags: [network, cisco, stp, etherchannel, lacp, troubleshooting, cml]
pubDate: 2026-12-20
---

スイッチどうしのケーブルが1本だけだと、その1本が抜けただけで通信が止まります。そこで2本以上でつなぎますが、**スイッチは輪（ループ）になると、ブロードキャストが回り続けてネットワーク全体が止まります**。

この「冗長にしたいが、ループは困る」を解決するのが **STP** と **EtherChannel** です。サーバー構築でも、NIC チーミングの設定をスイッチと合わせるときに必ず関わります。

今回の一番の目的は、**ping が通るだけでは「正常」と言えない**とわかることです。冗長化は、壊れていても普段は気づけません。

## このハンズオンのゴール

- `show spanning-tree` を読み、どのポートが止められていて、それはなぜかを説明できる
- ルートブリッジを意図したスイッチに決め、リンクが切れたときの切り替わりを確かめられる
- LACP でリンクを束ね、正しく束ねられているかを `show` で判断できる
- 通信はできているのに冗長化が壊れている状態を、見つけて直せる

## 所要時間と費用

| 項目 | 目安 |
|---|---|
| 所要時間 | 約80分 |
| 費用 | 0円（CML-Free を使う） |

## 前提知識

- [Cisco IOS の基本操作](/handson/202612-cisco-ios-basics)の内容（モード、トランク、Tera Term での CML への接続）
- CML の VM（VMID 9100）が残っていること

## 構成

```mermaid
flowchart TB
  A["PC-A<br>192.168.10.10"] ---|"E0/3"| S1["SW1（コア1）"]
  S2["SW2（コア2）"] ---|"E0/3"| B["PC-B<br>192.168.10.20"]
  S1 ===|"E0/0 - E0/0"| S2
  S1 ===|"E0/1 - E0/1"| S2
  S1 ===|"E0/2 - E0/0"| S3["SW3（フロア用）"]
  S2 ===|"E0/2 - E0/1"| S3
```

- 太い線はすべてトランクで、VLAN 10 と 20 を通します。SW1 と SW2 の間は2本です。
- PC は2台とも VLAN 10 です。VLAN 20 は、VLAN ごとに STP の結果を変えられることを見るために使います。
- VLAN・トランク・Rapid PVST+（切り替わりの速い STP）は設定済みです。**STP の優先順位は初期値のまま**にしてあります。

## 環境の準備

**Proxmox の Shell**

```bash
# CML を起動する
qm start 9100
```

1. VM 9100 のコンソールで ＜CMLのIP＞ を確認し（前回と変わることがある）、ブラウザで `https://＜CMLのIP＞` に `admin` でログインする
2. 前回のラボ（`ios-basics`・`ios-trouble`）が残っていれば、「Stop」→「Wipe」→「Delete」で削除する
3. [stp-basics.yaml](https://raw.githubusercontent.com/koikoi1998/koikoi-blog-20260723/main/envs/202612-stp-etherchannel/stp-basics.yaml) を右クリックで保存し、「Import」して「Start」する
4. Tera Term で ＜CMLのIP＞ のポート 22 に接続し、`open /stp-basics/SW1/0` で SW1 に入る。**ウィンドウを増やして、SW2・SW3・PC-B にも接続する**（Step 2 以降で、ping を流しながらスイッチを操作するため）

PC のユーザー名とパスワードは、どちらも `cisco` です。

> `!` で始まる行は IOS のコメントです。日本語のコメントは、コンソールに貼ると文字化けすることがあります。**貼り付けた後にプロンプトを見て、`SW1(config)#` のはずが `SW1#` に戻っているなど、途中で設定モードから抜けていたら**、`configure terminal` からやり直し、`!` の行を除いて貼り付けます。

## Step 1：STP が止めているポートを見つける

### やること

**SW1・SW2・SW3 のそれぞれ**

```
! 特権モードに入る（プロンプトが > から # に変わる）
enable
! VLAN 10 のルートブリッジと、各ポートの役割を表示する
show spanning-tree vlan 10
```

3台の結果をメモに書き出します。

| 項目 | SW1 | SW2 | SW3 |
|---|---|---|---|
| Bridge ID の Priority | | | |
| Bridge ID の Address（MAC アドレス） | | | |
| `This bridge is the root` があるか | | | |
| `Altn BLK` のポート | | | |

**表が埋まったら、「なぜそのスイッチがルートになったのか」を自分の言葉で書いてから**、次へ進みます。

### 期待される結果

ルートブリッジはどれか1台だけです。**どれになるかは、環境によって違います。** ルートではないスイッチでは、次のように表示されます（SW1 がルートの場合の SW2 の例）。

```
VLAN0010
  Spanning tree enabled protocol rstp
  Root ID    Priority    32778
             Address     aabb.cc00.0100
             Cost        100
             Port        1 (Ethernet0/0)
  Bridge ID  Priority    32778  (priority 32768 sys-id-ext 10)
             Address     aabb.cc00.0200

Interface           Role Sts Cost      Prio.Nbr Type
------------------- ---- --- --------- -------- --------------------------------
Et0/0               Root FWD 100       128.1    P2p
Et0/1               Altn BLK 100       128.2    P2p
Et0/2               Desg FWD 100       128.3    P2p
Et0/3               Desg FWD 100       128.4    P2p
```

### 何が起きているか

STP は、スイッチどうしで **BPDU** という情報を交換し、次の順で「使うポート」と「止めるポート」を決めます。

1. **ルートブリッジを1台決める。** Bridge ID（優先順位＋MAC アドレス）が一番小さいスイッチがなります
2. 残りのスイッチは、**ルートに一番近いポート**を1つ選びます（`Root`）
3. それ以外で輪になるポートを止めます（`Altn BLK`）

| Role | 意味 |
|---|---|
| `Root` | ルートブリッジへ向かう、一番近いポート |
| `Desg` | そのケーブルで、データを流す側のポート |
| `Altn` | ルートへの予備の道。普段は止めてある |

- 優先順位が全部同じ（32768）なら、**MAC アドレスの小ささだけで決まります**。性能とは関係がないので、古いフロア用スイッチがネットワークの中心になることもあります。
- `32778` は、優先順位 32768 に VLAN 番号 10 を足した値です。STP は VLAN ごとに別々に計算されます。
- 止められたポートも、リンクは up のままです。**`show ip interface brief` だけでは、止まっていることに気づけません。**

## Step 2：ルートブリッジを自分で決めて、切り替わりを見る

### やること

VLAN 10 は SW1 を中心にします。SW1 が故障したら SW2 が引き継ぐようにします。

**① SW1**

```
! 設定モードに入る
configure terminal
! VLAN 10 の優先順位を 4096 にする（小さいほどルートになりやすい。4096 の倍数）
spanning-tree vlan 10 priority 4096
! 特権モードまで一気に戻る
end
```

**② SW2**

```
! 設定モードに入る
configure terminal
! VLAN 10 の優先順位を 8192 にする（小さいほどルートになりやすい。4096 の倍数）
spanning-tree vlan 10 priority 8192
! 特権モードまで一気に戻る
end
```

**ここからは自分で組み立てます。** VLAN 20 は逆に、**SW2 をルート、SW1 を控え**にしてください。できたら `show spanning-tree vlan 20` で確かめます。

<details>
<summary>答えを見る（自分で打ってから開く）</summary>

**SW2**

```
! 設定モードに入る
configure terminal
! VLAN 20 の優先順位を 4096 にする（小さいほどルートになりやすい。4096 の倍数）
spanning-tree vlan 20 priority 4096
! 特権モードまで一気に戻る
end
```

**SW1**

```
! 設定モードに入る
configure terminal
! VLAN 20 の優先順位を 8192 にする（小さいほどルートになりやすい。4096 の倍数）
spanning-tree vlan 20 priority 8192
! 特権モードまで一気に戻る
end
```

SW3 で `show spanning-tree vlan 10` と `show spanning-tree vlan 20` を比べると、止まっているポートが入れ替わっています。2本の上りリンクを、VLAN ごとに使い分けられたということです。

</details>

次に、使っているリンクを切ります。SW2 の `Root` ポートが `Et0/0` であることを確かめてから始めます。

**① PC-B**

```bash
# PC-A に ping を流し続ける（Ctrl+C で止める）
ping 192.168.10.10
```

**② SW2**

```
! 設定モードに入る
configure terminal
! Ethernet0/0 の設定モードに入る
interface Ethernet0/0
! IF を止める
 shutdown
! 特権モードまで一気に戻る
end
! VLAN 10 のルートブリッジと、各ポートの役割を表示する
show spanning-tree vlan 10
```

① の ping を見て、`seq` の番号が何個飛んだかをメモします。

**③ SW2**（元に戻す）

```
! 設定モードに入る
configure terminal
! Ethernet0/0 の設定モードに入る
interface Ethernet0/0
! IF を有効にする
 no shutdown
! 特権モードまで一気に戻る
end
```

### 期待される結果

止まっていた `Et0/1` が `Altn BLK` から `Root FWD` に変わります。ping は途切れないか、数個だけ飛んで続きます。

```
Interface           Role Sts Cost      Prio.Nbr Type
------------------- ---- --- --------- -------- --------------------------------
Et0/1               Root FWD 100       128.2    P2p
Et0/2               Desg FWD 100       128.3    P2p
```

### 何が起きているか

- `Altn` は「ルートへの予備の道」だとわかっているので、`Root` ポートが落ちると**すぐに切り替わります**。これが Rapid PVST+（RSTP）の特長です。古い方式の STP では、30〜50秒止まります。
- 前回のハンズオンで、ポートを設定した直後に30秒ほど ping が通らなかったのは、STP がループの有無を確かめていた時間です。
- ルートブリッジの場所は、**データの通り道を決めます**。どの通信もルートを中心とした木の形に沿って流れるので、中心には性能が高く、止めにくいスイッチを置きます。

## Step 3：端末のポートを、安全に速くする

### やること

PC やサーバーをつなぐポートは、ループの確認を待たずに使えるようにします。そのかわり、**間違ってスイッチがつながれたら止める**設定を必ず組み合わせます。

**SW1**

```
! 設定モードに入る
configure terminal
! Ethernet0/3 の設定モードに入る
interface Ethernet0/3
! ループの確認を待たず、すぐに通信できるようにする
 spanning-tree portfast
! このポートに BPDU が届いたら、ポートを止める
 spanning-tree bpduguard enable
! 特権モードまで一気に戻る
end
! PortFast が有効になったか確認する
show spanning-tree interface Ethernet0/3 portfast
```

ループの原因になるという警告が表示されます。端末用のポートなので、問題ありません。

**ここからは自分で組み立てます。** SW2 の PC-B 用のポートにも、同じ設定をしてください。

<details>
<summary>答えを見る（自分で打ってから開く）</summary>

**SW2**

```
! 設定モードに入る
configure terminal
! Ethernet0/3 の設定モードに入る
interface Ethernet0/3
! ループの確認を待たず、すぐに通信できるようにする
 spanning-tree portfast
! このポートに BPDU が届いたら、ポートを止める
 spanning-tree bpduguard enable
! 特権モードまで一気に戻る
end
```

</details>

### 期待される結果

```
VLAN0010            enabled
```

### 何が起きているか

- PortFast が無いと、サーバーを起動してリンクが up した後、通信できるまで待たされることがあります。**DHCP の取得やネットワークブート（PXE）が、その間に時間切れで失敗する**のは、現場でよくある例です。
- BPDU は、スイッチだけが送ります。端末用のポートに BPDU が届いたなら、誰かがそこにスイッチをつないだということです。BPDU Guard はポートを `err-disabled`（異常のため停止）にして、ループを未然に防ぎます。
- **スイッチどうしをつなぐポートには、この2つを付けません。** 相手のスイッチから正常に届く BPDU で、ポートが止まってしまいます。

## Step 4：2本のリンクを束ねる

### やること

今の SW1 と SW2 の間は、2本あるのに1本しか使えていません。LACP で束ねて、**STP から見て1本の太いリンク**にします。

**SW1**

```
! 設定モードに入る
configure terminal
! 束ねた後の、論理的な1つの IF を作る
interface Port-channel1
! どこにつながっているかをメモとして残す
 description to SW2
! タグの方式を 802.1Q にする
 switchport trunk encapsulation dot1q
! トランクポートにする
 switchport mode trunk
! 2つのポートをまとめて設定する
interface range Ethernet0/0 - 1
! Port-channel1 のメンバーにし、LACP で相手に呼びかける
 channel-group 1 mode active
! 特権モードまで一気に戻る
end
! 束の状態と、メンバーのポートを表示する
show etherchannel summary
```

**この時点で `show etherchannel summary` のポートの横に付いている文字をメモします。** SW2 は、まだ束ねる設定をしていません。

**ここからは自分で組み立てます。** SW2 側も設定して、束ねてください。

<details>
<summary>答えを見る（自分で打ってから開く）</summary>

**SW2**

```
! 設定モードに入る
configure terminal
! 束ねた後の、論理的な1つの IF を作る
interface Port-channel1
! どこにつながっているかをメモとして残す
 description to SW1
! タグの方式を 802.1Q にする
 switchport trunk encapsulation dot1q
! トランクポートにする
 switchport mode trunk
! 2つのポートをまとめて設定する
interface range Ethernet0/0 - 1
! Port-channel1 のメンバーにし、LACP で相手に呼びかける
 channel-group 1 mode active
! 特権モードまで一気に戻る
end
```

</details>

両側ができたら、SW2 で確認します。

```
! 束の状態と、メンバーのポートを表示する
show etherchannel summary
! VLAN 10 のルートブリッジと、各ポートの役割を表示する
show spanning-tree vlan 10
```

最後に、**メンバーを1本だけ切ります**。PC-B から `ping 192.168.10.10` を流したまま、SW2 の `Ethernet0/0` を自分で `shutdown` し、ping と `show etherchannel summary` と `show spanning-tree vlan 10` を見ます。確認したら元に戻します。

### 期待される結果

束ねた後の SW2 の表示です。

```
Group  Port-channel  Protocol    Ports
------+-------------+-----------+-----------------------------------------------
1      Po1(SU)         LACP        Et0/0(P)    Et0/1(P)
```

`show spanning-tree vlan 10` から `Et0/0` と `Et0/1` が消え、`Po1` だけになります。

```
Interface           Role Sts Cost      Prio.Nbr Type
------------------- ---- --- --------- -------- --------------------------------
Et0/2               Desg FWD 100       128.3    P2p
Et0/3               Desg FWD 100       128.4    P2p Edge
Po1                 Root FWD 56        128.65   P2p
```

### 何が起きているか

| 文字 | 意味 |
|---|---|
| `P` | 束ねられている（正常） |
| `s` | 停止中。相手から LACP の返事が無い |
| `I` | 束ねられず、1本のポートとして単独で動いている |
| `D` | リンクが落ちている |
| `SU`（Po1 の横） | L2 の束として使用中 |

- 片側だけ設定したときに `s` になるのは、**LACP が相手と合意できるまで束ねない**からです。合意せずに束ねると、ループや通信不良の原因になります。
- STP は Po1 を1本のポートとして見ます。だから2本とも使え、メンバーが1本切れても **STP の計算はやり直しになりません**。
- 1つの通信は、いつも同じ1本を通ります（送信元と宛先の組み合わせで振り分ける）。**2本束ねても、1つのファイルコピーが2倍速くなるわけではありません。** たくさんの通信を分散できるという意味です。
- 仮想環境では、片側で切ったことに相手がすぐ気づかず、ping がしばらく途切れることがあります。実機でも、間に別の装置が入っていると同じことが起きます。
- サーバーの NIC チーミングも同じ仕組みです。**スイッチが LACP なら、サーバー側も LACP にする**必要があります。

## Step 5：「ping は通っています」と言われたネットワークを点検する

### やること

別の人が、Step 4 までと同じ設計で作ったネットワークを引き継ぎます。「ping は通っているので問題ありません」と言われました。**設計どおりになっていない所が3つあります。** コマンドは示しません。

1. CML の画面で `stp-basics` を「Stop」する（機器の数の上限があるので、**止めないと次のラボが起動できません**）
2. [stp-trouble.yaml](https://raw.githubusercontent.com/koikoi1998/koikoi-blog-20260723/main/envs/202612-stp-etherchannel/stp-trouble.yaml) を右クリックで保存し、「Import」して「Start」する（**中身は答えなので読まない**）
3. Tera Term で `/stp-trouble/` の各機器に接続し、1分ほど待つ

点検表を埋めます。

| 設計 | 最初 | 直した後 |
|---|---|---|
| PC-A と PC-B が通信できる | | |
| VLAN 10 のルートは SW1 | | |
| VLAN 20 のルートは SW2 | | |
| SW1 と SW2 の間は、2本とも束ねられている | | |
| SW3 は、SW1 と SW2 の両方につながっている | | |

1つ直すごとに、**予想 → 確かめたコマンド → 原因 → 直したコマンド**をメモに残します。全部直り、表がすべて ◯ になったのを**確かめてから**、3台とも保存します。

<details>
<summary>ヒント：考え方</summary>

- 設計の1行ごとに、「それを確かめられる `show` コマンドは何か」を考えます。
- リンクの両側を見ます。片方の設定が正しくても、相手側が違うことがあります。
- 自分で止めた覚えがないのに止まっているポートは、スイッチが異常を見つけて止めた可能性があります。

</details>

<details>
<summary>ヒント：使うコマンド</summary>

`show spanning-tree root`、`show spanning-tree vlan 20`、`show etherchannel summary`、`show interfaces status`、`show interfaces status err-disabled`、`show running-config interface Ethernet0/0`

</details>

### 期待される結果

3つとも直せたら、答えを確かめます。

<details>
<summary>VLAN 20 のルートが SW2 ではない原因</summary>

SW3 に `spanning-tree vlan 20 priority 0` が設定されていました。SW2 の 4096 より小さいので、フロア用の SW3 がルートになっていました。

**SW3**

```
! 設定モードに入る
configure terminal
! VLAN 20 の優先順位を初期値（32768）に戻す
no spanning-tree vlan 20 priority
! 特権モードまで一気に戻る
end
```

現場での例：別の場所で使っていたスイッチを、**設定を消さずに**つないだ。通信はできますが、VLAN 20 の通り道が、性能の低いフロア用スイッチを中心に組み直されてしまいます。

</details>

<details>
<summary>SW1 と SW2 の間が1本しか束ねられていない原因</summary>

SW2 の `Ethernet0/1` に `channel-group` がありませんでした。SW1 の `show etherchannel summary` では `Et0/1(s)` と表示され、SW2 では `Et0/1` が出てきません。

**SW2**

```
! 設定モードに入る
configure terminal
! Ethernet0/1 の設定モードに入る
interface Ethernet0/1
! Port-channel1 のメンバーにし、LACP で相手に呼びかける
 channel-group 1 mode active
! 特権モードまで一気に戻る
end
```

SW1 だけを見ると「ポートの故障」に見えますが、原因は相手側の設定漏れでした。

</details>

<details>
<summary>SW3 と SW1 がつながっていない原因</summary>

SW3 の `Ethernet0/0` に BPDU Guard が設定されていました。SW1 から正常に届いた BPDU に反応して、ポートが `err-disabled` になっていました。

**SW3**

```
! 設定モードに入る
configure terminal
! Ethernet0/0 の設定モードに入る
interface Ethernet0/0
! BPDU Guard を外す
 no spanning-tree bpduguard enable
! IF を止める
 shutdown
! IF を有効にする
 no shutdown
! 特権モードまで一気に戻る
end
```

`err-disabled` は、**原因を取り除いてから** `shutdown` → `no shutdown` で復旧させます。原因が残ったまま開けても、また止まります。

現場での例：端末用ポートの設定をまとめて貼り付けたとき、上りのポートまで含めてしまった。

</details>

### 何が起きているか

- 3つとも、**ping では見つけられません**。予備の道が通信を肩代わりしているからです。しかし、残りの1本が切れた時点で通信が止まります。「冗長にしてあったのに止まった」という障害の多くは、**前から片方が壊れていた**というものです。
- だから、構築後の試験では「通信できること」に加えて、**「予備が待機していること」と「実際に切って切り替わること」**を確かめます。運用では、ポートの停止や束の状態を監視します。

## 撤去の前に：考えてみる問い

（🔍 は環境で確かめられる問い。撤去の前に取り組む）

まず何も見ずに自分の答えをメモに書き、そのあとで確かめたり調べたりします。「調べる前」と「調べた後」の答えは分けて残します。

- 🔍 SW1 と SW2 の間の2本を、両方とも切ったとします。PC-A と PC-B は通信できるでしょうか。できるなら、どこを通りますか。
- 🔍 `channel-group` のモードには、自分から呼びかける `active` と、呼びかけを待つ `passive` があります。両側の組み合わせ（active と active、active と passive、passive と passive）のうち、束ねられるのはどれでしょうか。
- 会議室の壁の LAN ポートに、誰かが小さなスイッチをつなぎ、余ったケーブルの両端をそのスイッチに挿してしまいました。会議室のポートに PortFast だけを設定していた場合と、BPDU Guard も設定していた場合で、何が変わるでしょうか。
- ESXi のホストを、NIC 2本でスイッチにつなぎます。ネットワーク担当者から「スイッチ側は LACP で束ねておきました」と言われました。サーバー側で何を確認し、どう返事をしますか。

## 撤去

### ラボを削除する

CML の画面で、`stp-basics` と `stp-trouble` のそれぞれについて、「Stop」→「Wipe」→「Delete」の順に実行します。ダッシュボードにラボが1つも無くなれば完了です。

### CML を停止する

CML の VM は次も使うので残し、停止だけしておきます。

**Proxmox の Shell**

```bash
# CML を停止する
qm shutdown 9100
# 確認（9100 が stopped）
qm list
```
