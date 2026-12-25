---
title: "VLANでスイッチを分割し、トランクの中身を見る"
description: "1台の仮想スイッチを VLAN で2つに分け、トランクポートを流れるタグを tcpdump で見る。最後に、サーバー側からは同じに見える障害を自分で切り分ける"
kind: handson
series: network
status: done
env: [proxmox]
tags: [network, vlan, trunk, troubleshooting, tcpdump, proxmox]
pubDate: 2026-12-19
updatedDate: 2026-12-20
---

[最初のハンズオン](/handson/202612-linux-router-basics)では、スイッチを2つ用意してネットワークを分けました。実際の現場では、スイッチを増やす代わりに、**1台のスイッチを VLAN で分割します**。今回は、その VLAN を自分で設定し、ケーブルの中を流れる「タグ」を目で見ます。

サーバー構築の現場では、「ESXi のポートグループに VLAN ID を設定する」「ネットワーク担当者に、スイッチのポートをトランクにしてもらう」という形で必ず出てきます。つながらないときに、**サーバー側とスイッチ側のどちらの問題かを切り分けられる**ようになるのが、今回の一番の目的です。

## このハンズオンのゴール

- アクセスポートとトランクポートの違いを、キャプチャで見たタグの有無で説明できる
- VLAN が違うとルーターが必要になる理由を、ARP が届く範囲で説明できる
- 「ゲートウェイに届かない」という障害で、サーバーの IP 設定・アクセス VLAN・トランクの許可 VLAN・ルーティングのどこが原因かを切り分けられる

## 所要時間と費用

| 項目 | 目安 |
|---|---|
| 所要時間 | 約90分 |
| 費用 | 0円（自宅の Proxmox のみ） |

## 前提知識

- [最初のハンズオン](/handson/202612-linux-router-basics)の内容（ARP、デフォルトゲートウェイ、転送、Tera Term の SSH 転送）
- Proxmox に、テンプレート（VMID 9000）・公開鍵（`/root/lab_ed25519.pub`）・snippets の設定が残っていること（[前回のハンズオン](/handson/202612-vm-build-script)で使ったもの）

## 構成

```mermaid
flowchart TB
  PC[作業PC<br>Tera Term] -- SSH --> R
  subgraph PVE[Proxmox]
    R["VM 931 lab-router<br>eth1.10: 192.168.10.1<br>eth1.20: 192.168.20.1"]
    A["VM 932 lab-client-a<br>eth1: 192.168.10.10"]
    B["VM 933 lab-client-b<br>eth1: 192.168.20.10"]
    SW["vmbr931（業務用スイッチ）<br>VLAN 10 と VLAN 20 に分割"]
    M["vmbr932（管理用スイッチ）<br>192.168.99.0/24"]
    R ==>|トランク VLAN 10,20| SW
    SW ---|アクセス VLAN 10| A
    SW ---|アクセス VLAN 20| B
    R -.- M
    M -.- A
    M -.- B
  end
```

- **業務用（eth1）と管理用（eth0）で NIC を分けています。** SSH は管理用を通るので、業務用の VLAN をどれだけ壊しても SSH は切れません。現場のサーバーが管理用の NIC を別に持つのも、同じ理由です。
- デフォルトゲートウェイは**業務用の eth1 にだけ**設定しています。
- 業務用 NIC の MAC アドレスは、見分けやすい値に固定しています。キャプチャで `31:01` ならルーター、`32:01` なら A、`33:01` なら B です。

### 用語の対応表

| 今回（Proxmox / Linux） | Cisco | VMware ESXi | Hyper-V |
|---|---|---|---|
| アクセスポート：`tag=10` | `switchport access vlan 10` | ポートグループの VLAN ID を `10` | `Set-VMNetworkAdapterVlan -Access -VlanId 10` |
| トランクポート：`trunks=10;20` | `switchport mode trunk`<br>`switchport trunk allowed vlan 10,20` | ポートグループの VLAN ID を `4095`（全 VLAN を通す） | `Set-VMNetworkAdapterVlan -Trunk -AllowedVlanIdList 10,20 -NativeVlanId 1` |
| VLAN ごとの IF：`eth1.10` | `interface Gi0/0.10`<br>`encapsulation dot1Q 10` | （ゲスト OS 側で設定） | （ゲスト OS 側で設定） |
| 確認：`bridge -compressvlans vlan show` | `show vlan brief`<br>`show interfaces trunk` | ポートグループの設定画面 | `Get-VMNetworkAdapterVlan` |

## 環境の準備

### 準備1：VM を作る

**Proxmox の Shell**

```bash
# 作業フォルダを作って移動する
mkdir -p /root/labs/202612-vlan-trunk && cd /root/labs/202612-vlan-trunk
# スクリプトを4つダウンロードする
for f in vars.sh create.sh break.sh destroy.sh; do curl -fsSLO https://raw.githubusercontent.com/koikoi1998/koikoi-blog-20260723/main/envs/202612-vlan-trunk/$f; done
# CI_PASSWORD を自分で決めたパスワードに変える（Ctrl+O で保存、Ctrl+X で閉じる）
nano vars.sh
```

`create.sh` は実行前に `less create.sh` で読んで構いません。**`break.sh` は Step 4 の答えが書いてあるので、読まないでおきます。**

```bash
# ブリッジ2つと VM 3台を作る（数分かかる）
bash create.sh
```

「完了」と表示されたら、Web 画面の VM 931（lab-router）の「概要」で IP を確認します。192.168 で始まらない方が **＜ルーターのIP＞** です（ホームルーターが 192.168 で始まる IP を配っている場合は、192.168.99.1 ではない方です）。

### 準備2：Tera Term で3台に接続する

SSH は管理用の IP を使うので、ポート転送を2つ追加します。**lab-router に接続する前に**設定します。

1. Tera Term を起動し、「新しい接続」は「キャンセル」で閉じる
2. 「設定」→「設定の読み込み」で `TERATERM_lab.ini` を読み込む
3. 「設定」→「SSH転送」→「追加」で、次の2つを追加する

| ローカルのポート | リッスン | リモート側ホスト | ポート |
|---|---|---|---|
| 31022 | 127.0.0.1 | 192.168.99.10 | 22 |
| 32022 | 127.0.0.1 | 192.168.99.20 | 22 |

4. 「設定」→「設定の保存」で `TERATERM_lab.ini` に上書きする

続けて3台に接続します（ユーザー名 `ubuntu`、秘密鍵は `lab_ed25519`）。

| ウィンドウ | ホスト | ポート |
|---|---|---|
| Tera Term 1：lab-router（開いたままにする） | ＜ルーターのIP＞ | 22 |
| Tera Term 2：lab-client-a | 127.0.0.1 | 31022 |
| Tera Term 3：lab-client-b | 127.0.0.1 | 32022 |

## Step 1：VLAN が無いと、IP を分けてもネットワークは分かれていない

### やること

A（192.168.10.10）と B（192.168.20.10）は別の IP ネットワークですが、同じスイッチ vmbr931 につながっていて、VLAN はまだ設定していません。A が出した ARP が、B に見えるかを確かめます。

**① lab-client-b**

```bash
# 192.168.10.99 に関する ARP だけを、MAC アドレス付きで表示する（Ctrl+C で止める）
sudo tcpdump -nel -i eth1 arp host 192.168.10.99
```

**② lab-client-a**

```bash
# 存在しない IP に ping して、ARP の問い合わせを出させる
ping -c 2 192.168.10.99
```

見終わったら、① を Ctrl+C で止めます。

次に、スイッチの状態を見ておきます。

**Proxmox の Shell**

```bash
# スイッチのポートごとの VLAN を表示する（-compressvlans は、連続する番号を「2-4094」のようにまとめる）
bridge -compressvlans vlan show
```

### 期待される結果

**lab-client-b**（A が出した ARP が届いている）

```
02:00:00:09:32:01 > ff:ff:ff:ff:ff:ff, ethertype ARP (0x0806), length 42: Request who-has 192.168.10.99 tell 192.168.10.10, length 28
```

**Proxmox の Shell**（`tap931i1`・`tap932i1`・`tap933i1` の行だけを抜粋。ほかのブリッジのポートも表示されます）

```
port              vlan-id
tap931i1          1 PVID Egress Untagged
                  10
                  20
tap932i1          1 PVID Egress Untagged
                  2-4094
tap933i1          1 PVID Egress Untagged
                  2-4094
```

### 何が起きているか

- **IP アドレスを分けても、スイッチから見れば同じネットワークのまま**です。ARP はブロードキャストなので、同じスイッチの全ポートに届きます。B は 192.168.20.0/24 のサーバーなのに、192.168.10.0/24 の ARP が見えています。
- `tap932i1` は「VM **932** の **net1** がつながっているスイッチのポート」です。Cisco の `Gi1/0/1` のようなポート名に当たります。
- 今は A も B も `1 PVID Egress Untagged` なので、どちらも VLAN 1 です。読み方は次のとおりです。

| 表示 | 意味 |
|---|---|
| `PVID` | **入ってきた**タグなしフレームを、この VLAN のものとして扱う |
| `Egress Untagged` | この VLAN のフレームを**出す**ときに、タグを外す |
| 番号だけ（`10`） | この VLAN のフレームを、**タグを付けたまま**通す |

## Step 2：アクセスポートにして、スイッチを2つに分ける

### やること

A のポートを VLAN 10 のアクセスポートにします。

**Proxmox の Shell**

```bash
# A（VM 932）の業務用 NIC を、VLAN 10 のアクセスポートにする
qm set 932 --net1 virtio=02:00:00:09:32:01,bridge=vmbr931,tag=10
```

**ここからは自分で組み立てます。** B（VM 933、MAC アドレスは `02:00:00:09:33:01`）のポートを、**VLAN 20** のアクセスポートにしてください。

<details>
<summary>答えを見る（自分で打ってから開く）</summary>

```bash
# B（VM 933）の業務用 NIC を、VLAN 20 のアクセスポートにする
qm set 933 --net1 virtio=02:00:00:09:33:01,bridge=vmbr931,tag=20
```

VMID・MAC アドレス・tag の3か所が変わります。MAC アドレスを書かないと Proxmox が新しい MAC アドレスを付けてしまい、別の NIC に交換したのと同じことになるので、今の値を必ず書きます。

</details>

設定できたら、`bridge -compressvlans vlan show` でポートの VLAN を確かめ、Step 1 と同じ方法で、A の ARP が B に届くかをもう一度試します。

### 期待される結果

```
tap932i1          10 PVID Egress Untagged
tap933i1          20 PVID Egress Untagged
```

lab-client-b の tcpdump には、**何も表示されません**。

### 何が起きているか

- スイッチは、フレームを**同じ VLAN のポートにしか転送しません**。A のフレームは VLAN 10 なので、VLAN 20 の B には届きません。1台のスイッチが、論理的に2台に分かれました。
- A と B の中では何も設定していません。**アクセスポートにつながるサーバーは、自分がどの VLAN にいるかを知りません**。VLAN を決めているのはスイッチ側です。
- VM は起動したままで反映されます。現場でポートグループを変更すると、サーバーを止めなくても通信が切り替わる（＝間違えるとその場で通信が切れる）のと同じです。

## Step 3：トランクとルーターで、VLAN どうしをつなぐ

### やること

分けた VLAN の間で通信するには、ルーターが要ります。ルーターのポート（`tap931i1`）は、`create.sh` が **VLAN 10 と 20 を通すトランクポート**にしてあります。まず、ルーターに何が届いているかを見ます。

**① lab-router**

```bash
# eth1 に届く ARP を、VLAN のタグも含めて表示する（Ctrl+C で止める）
sudo tcpdump -nel -i eth1 vlan and arp
```

**② lab-client-a**

```bash
# ゲートウェイに ping する（まだ届かない）
ping -c 2 192.168.10.1
```

① に `vlan 10` と付いた ARP が届いているのを確認したら、Ctrl+C で止めます。届いているのに返事をしないのは、ルーターに VLAN 10 を受け取るインターフェースが無いからです。再起動しても残るように、設定ファイルで作ります。

**lab-router**

```bash
# VLAN 10 を受け取るインターフェース eth1.10 の設定ファイルを書く
sudo tee /etc/netplan/60-vlan.yaml > /dev/null <<'YAML'
network:
  version: 2
  vlans:
    eth1.10:
      id: 10
      link: eth1
      addresses: [192.168.10.1/24]
YAML
# ほかのユーザーから読めないようにする（netplan が警告を出すため）
sudo chmod 600 /etc/netplan/60-vlan.yaml
# 反映する
sudo netplan apply
# 確認する
ip -br addr
```

A から 192.168.10.1 に ping が通れば成功です。

**ここからは自分で組み立てます。** `sudo nano /etc/netplan/60-vlan.yaml` でファイルを開き、**VLAN 20（192.168.20.1/24）** のインターフェースを追加して、反映してください。

<details>
<summary>答えを見る（自分で書いてから開く）</summary>

```yaml
network:
  version: 2
  vlans:
    eth1.10:
      id: 10
      link: eth1
      addresses: [192.168.10.1/24]
    eth1.20:
      id: 20
      link: eth1
      addresses: [192.168.20.1/24]
```

`eth1.20` は `eth1.10` と同じ深さ（スペース4つ）に揃えます。保存したら `sudo netplan apply` で反映します。

</details>

最後に、A から B への ping 1回が、トランクをどう流れるかを見ます。

**① lab-router**

```bash
# eth1 を流れる ping を、VLAN のタグも含めて表示する（Ctrl+C で止める）
sudo tcpdump -nel -i eth1 vlan and icmp
```

**② lab-client-a**

```bash
# B に ping を1回だけ送る
ping -c 1 192.168.20.10
```

### 期待される結果

**lab-client-a**

```
64 bytes from 192.168.20.10: icmp_seq=1 ttl=63 time=0.5 ms
```

**lab-router**（ping 1回で4行。読みやすいように一部を省略）

```
02:00:00:09:32:01 > 02:00:00:09:31:01, 802.1Q, vlan 10, 192.168.10.10 > 192.168.20.10: ICMP echo request
02:00:00:09:31:01 > 02:00:00:09:33:01, 802.1Q, vlan 20, 192.168.10.10 > 192.168.20.10: ICMP echo request
02:00:00:09:33:01 > 02:00:00:09:31:01, 802.1Q, vlan 20, 192.168.20.10 > 192.168.10.10: ICMP echo reply
02:00:00:09:31:01 > 02:00:00:09:32:01, 802.1Q, vlan 10, 192.168.20.10 > 192.168.10.10: ICMP echo reply
```

### 何が起きているか

```mermaid
sequenceDiagram
  participant A as A（VLAN 10）
  participant S as スイッチ vmbr931
  participant R as ルーター
  participant B as B（VLAN 20）
  A->>S: タグなし
  S->>R: タグ 10 を付ける
  Note over R: eth1.10 で受け取り<br>eth1.20 から送り出す
  R->>S: タグ 20
  S->>B: タグを外す
```

- **トランクは、1本のケーブルに複数の VLAN を通すための仕組み**です。そのままではどの VLAN のフレームか区別できないので、スイッチが VLAN 番号の**タグ（802.1Q）**を付けて送ります。
- A と B が送受信するフレームにタグはありません。タグが付くのは**トランクの区間だけ**です。A で `sudo tcpdump -nel -i eth1 icmp` を実行しながら ping すると、`vlan` の表示が無いことを確かめられます。
- 同じ ping が eth1 に2回ずつ現れるのは、**VLAN 10 で入り、VLAN 20 で同じ NIC から出ていく**からです。この構成を、1本の線で VLAN 間をつなぐことから **Router on a Stick** と呼びます。
- VLAN が変わっても、ルーティングの動きは最初のハンズオンと同じです。MAC アドレスは付け替わり、IP アドレスは変わらず、TTL は1減ります。

## Step 4：障害を切り分ける

### やること

`break.sh` で障害を1つずつ仕込みます。**コマンドは示しません。** 何を調べるかを自分で決めて、原因を見つけ、直してください。

**Proxmox の Shell**

```bash
# 作業フォルダに移動する
cd /root/labs/202612-vlan-trunk
# 障害1を仕込む（障害2・3は、末尾の数字を変える）
bash break.sh 1
```

障害ごとに、次の順で進めます。

1. 下の表を埋める（メモに ◯ と × を書く）
2. 原因がありそうな場所を**先に予想する**
3. 予想を確かめるコマンドを打つ
4. 原因の設定を直し、表がすべて ◯ になることを確かめる

| 確認 | 障害1 | 障害2 | 障害3 |
|---|---|---|---|
| A → 自分のゲートウェイ（192.168.10.1） | | | |
| B → 自分のゲートウェイ（192.168.20.1） | | | |
| A → B（192.168.20.10） | | | |

次の障害を仕込むと、前の障害は自動で直ります。途中でわからなくなったら、`bash break.sh reset` で正しい状態に戻せます。

<details>
<summary>ヒント：調べる場所と順番</summary>

「自分のゲートウェイに届くか」で、調べる場所が大きく2つに分かれます。

- **届かない** → 同じ VLAN の中（L2）の問題。サーバーの IP とマスク、アクセスポートの VLAN、トランクで許可されている VLAN を調べる
- **届く** → VLAN の中は正常。ルーターの中（L3）の問題。インターフェース、経路、転送の設定を調べる

スイッチの状態は Proxmox の Shell の `bridge -compressvlans vlan show`、ルーターに届いているかは lab-router の tcpdump で見ます。

</details>

### 期待される結果

3つとも原因を見つけて直せたら、答えを確かめます。

<details>
<summary>障害1の答え</summary>

**原因**：B のポートの VLAN が 20 ではなく 30 になっていた（アクセス VLAN の設定ミス）。

| A → GW | B → GW | A → B |
|---|---|---|
| ◯ | × | × |

`bridge -compressvlans vlan show` で、`tap933i1` が `30 PVID Egress Untagged` になっています。

```bash
# B のポートを VLAN 20 に戻す
qm set 933 --net1 virtio=02:00:00:09:33:01,bridge=vmbr931,tag=20
```

現場での例：新しい VM を、間違ったポートグループにつないだ。**その VM だけ**がつながらず、同じ VLAN のほかのサーバーは正常です。

</details>

<details>
<summary>障害2の答え</summary>

**原因**：ルーターへのトランクで、VLAN 20 が許可されていなかった。

| A → GW | B → GW | A → B |
|---|---|---|
| ◯ | × | × |

**表は障害1とまったく同じ**です。B のポートは正しく VLAN 20 なのに、`tap931i1` に `20` がありません。

```bash
# ルーターのポートで、VLAN 10 と 20 を通す（; があるので引用符で囲む）
qm set 931 --net1 "virtio=02:00:00:09:31:01,bridge=vmbr931,trunks=10;20"
```

変更の前に `qm config 931 | grep ^net1` で今の値を表示し、`trunks` だけを直すと安全です。MAC アドレスを書き間違えると NIC の交換と同じ扱いになり、ルーターの eth1 が消えて VLAN 10 まで止まります（[補足：MAC アドレスを間違えたときに起きること](/handson/202612-vlan-trunk/notes/01-mac-mistake)）。

現場での例：新しい VLAN を追加したとき、ESXi につながる物理スイッチのトランクに、その VLAN を許可し忘れた。**その VLAN のサーバー全部**がつながりません。

</details>

<details>
<summary>障害3の答え</summary>

**原因**：ルーターの転送（`net.ipv4.ip_forward`）が無効になっていた。

| A → GW | B → GW | A → B |
|---|---|---|
| ◯ | ◯ | × |

どちらも自分のゲートウェイには届くので、VLAN は正常です。ルーターの eth1 で tcpdump すると、VLAN 10 で入ってきた ping が、VLAN 20 で出ていきません。

```bash
# 設定ファイルを読み直して、転送を有効に戻す（lab-router で実行）
sudo sysctl --system
```

ファイル（`/etc/sysctl.d/90-lab-router.conf`）は `1` のままで、動いている値だけが `0` に変わっていました。「設定ファイルは正しいのに動かない」ときは、`sysctl net.ipv4.ip_forward` のように**今の値**を見ます。

</details>

### 何が起きているか

- **障害1と2は、サーバーの中からどれだけ調べても区別できません。** どちらも「ゲートウェイの ARP に返事が来ない」だけです。違いはスイッチの設定にしかありません。
- 現場では、スイッチを触れるのがネットワーク担当者だけということがよくあります。そのとき役に立つのが、**同じ VLAN のほかのサーバーはつながるか**という確認です。1台だけならそのサーバーのポート（障害1）、全部ならトランク（障害2）を疑えます。

| 症状 | 疑う場所 | 担当者への伝え方の例 |
|---|---|---|
| 1台だけゲートウェイに届かない | そのサーバーの IP 設定、ポートグループの VLAN ID | （まず自分の担当範囲を確認する） |
| 同じ VLAN の全台がゲートウェイに届かない | トランクの許可 VLAN | 「ESXi ホストにつながるポートで、VLAN 20 が許可されているか確認してください」 |
| ゲートウェイには届くが、別の VLAN に届かない | ルーティング、ファイアウォール | 「192.168.10.0/24 から 192.168.20.0/24 への通信が許可されているか確認してください」 |

## 撤去の前に：考えてみる問い

（🔍 は環境で確かめられる問い。撤去の前に取り組む）

1. **まず何も見ずに、自分の言葉で答えをメモに書きます。**
2. **🔍 の付いた問いは、今の環境で確かめます。** 始める前に `bash break.sh reset` で正しい状態に戻しておきます。
3. そのあとで調べるのは構いません。「調べる前の答え」と「調べた後の答え」を分けて残しておきます。

- 🔍 VLAN 10 と 20 の間の通信を、ルーターで禁止したとします。それでも、A から B に届く経路が1つ残っています。どこでしょうか。構成図を見て予想し、A から ping で確かめてください。現場では何に気をつければよいでしょうか。
- 🔍 lab-router で、`eth1` ではなく `eth1.10` を tcpdump すると、タグは見えるでしょうか。理由も考えてください。
- 🔍 lab-router を `sudo reboot` しても、A から B に ping は通るでしょうか。Step 3 で `ip` コマンドではなく netplan のファイルを使った理由と合わせて考えてください。
- ESXi 上に VLAN 30 のポートグループを新しく作り、VM を1台つなぎましたが、ゲートウェイに届きません。VLAN 10 の VM は正常です。何をどの順番で確認しますか。

## 撤去

### VM・ブリッジ・snippets を削除する

先に Tera Term の3つのウィンドウを閉じておきます。

**Proxmox の Shell**

```bash
# 作業フォルダに移動する
cd /root/labs/202612-vlan-trunk
# VM 3台・ブリッジ2つ・ルーター用のファイルを削除し、残っていないか確認する
bash destroy.sh
```

最後の「確認（何も表示されなければ撤去完了）」の下に、何も表示されなければ完了です。

### 撤去できたことを確認する

**Proxmox の Shell**

```bash
# VM の一覧（931〜933 が無い）
qm list
# ブリッジの一覧（vmbr931 と vmbr932 が無い）
ip -br link show type bridge
```

テンプレート（VMID 9000）・公開鍵・snippets の設定・`TERATERM_lab.ini` は、次も使うので残します。
