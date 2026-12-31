---
title: "Hinemos でネットワーク機器を監視し、Syslog と SNMP トラップを受ける"
description: "エージェントを入れられない Cisco のルーターとスイッチを、監視用のネットワークにつないだ Hinemos で監視する。SNMP の問い合わせ・Syslog・SNMP トラップの3つの経路を作り、どの経路が止まったかを切り分ける"
kind: handson
series: hinemos
status: todo
env: [proxmox]
tags: [hinemos, monitoring, snmp, syslog, snmp-trap, cisco, cml, troubleshooting]
pubDate: 2026-12-31
updatedDate: 2026-12-31
---

[前回](/handson/202612-hinemos-agent-linux)までは、監視される側が Linux サーバーでした。サーバーなら、エージェントや snmpd を入れて中を見られます。**ルーターやスイッチには、エージェントを入れられません。** 機器に最初から入っている SNMP と Syslog を使って監視します。

ネットワーク機器の監視には、向きの違う3つの経路があります。

| 経路 | 向き | 分かること |
|---|---|---|
| **SNMP の問い合わせ**（ポーリング） | マネージャー → 機器（161/udp） | 決まった間隔で問い合わせた「今の状態」（インターフェースが up か down か、など） |
| **Syslog** | 機器 → マネージャー（514/udp） | 機器が出したログ（`%LINK-5-CHANGED` など） |
| **SNMP トラップ** | 機器 → マネージャー（162/udp） | 機器が、何か起きたその場で送ってくる知らせ（`linkDown` など） |

もう一つ、今回はマネージャーに **NIC を2つ** 付けます。Web 画面や SSH に使う**管理用**のネットワークと、機器とだけ話す**監視用**のネットワークを分けます。監視用のネットワークを分けておくと、機器に「マネージャーからの問い合わせだけ受ける」「マネージャーにだけ送る」と設定しやすくなります。そのぶん、**機器に書くマネージャーの IP は、監視用の NIC のアドレス**にそろえる必要があります。

## このハンズオンのゴール

- ネットワーク機器を監視するときの3つの経路（SNMP の問い合わせ・Syslog・SNMP トラップ）の**向きとポート**を説明できる
- Cisco IOS に、SNMPv3 の読み取り・トラップの送信先・Syslog の送信先を設定できる
- Hinemos で、SNMP 監視（数値）・システムログ監視・SNMPTRAP 監視を作り、スコープにまとめられる
- Hinemos が、届いた Syslog とトラップを**どうやってノードに結び付けるか**を説明できる
- 監視が届かないとき、`tcpdump` と機器の `show` コマンドで、**どの経路のどこで止まっているか**を切り分けられる

## 所要時間と費用

| 項目 | 目安 |
|---|---|
| 所要時間 | 約90分（環境の準備に30分ほど。そのうち15分ほどはスクリプトを待つだけ） |
| 費用 | 0円（CML-Free を使う） |

## 前提知識

- [Hinemos マネージャーを閉じたネットワークに構築する](/handson/202612-hinemos-manager)（ノード・通知・監視・スコープ）
- [Hinemos エージェントで Linux サーバーの中を監視する](/handson/202612-hinemos-agent-linux)（SNMP の「不明」と「危険」の違い、`snmpwalk`）
- [Cisco IOS の基本操作](/handson/202612-cisco-ios-basics)（CML の起動、Tera Term での CML への接続、設定モード）

## 公式マニュアルと一緒に進める

これまでと同じ「Hinemos ver.7.2 基本機能マニュアル（Linux版マネージャ）」の rev7 を使います。各 Step の前に、次の章を読みます。

| Step | 先に読む章 | 読むときに見るところ |
|---|---|---|
| 準備 | 1.1.6 Hinemosを構成する機能（表 1-1-6-1） | 「NW機器」の列で、どの機能が使えるか（エージェントの要る機能は × になっている） |
| Step 1 | 2.2.9.2 マネージャサーバへの接続、2.2.9.3 マネージャサーバからの接続 | Syslog（514）・トラップ（162）・SNMP（161）の向き。※2 の「無通信タイムアウト」 |
| Step 3（ノード） | 4.1.5.1 ノード情報を作成する、4.1.5.2 ノード情報をSNMPから取得する（デバイスサーチ）、4.1.4.1 ノードの設定（SNMP 配下の項目） | デバイスサーチで何が自動で入るか |
| Step 3（監視） | 5.1.4.13 SNMP監視(数値)の設定、5.1.3.3.12 システムログ監視とは、5.1.4.24 システムログ監視(文字列)の設定、5.1.3.3.8 SNMPTRAP監視とは、5.1.4.12 SNMPTRAP監視(トラップ)の設定、5.1.7.3 HinemosマネージャでSNMPTRAPバージョン3を受信する、9.1.1.1.5.6 SNMPTRAP監視に関するHinemosプロパティ | 「syslog送信元ノードの特定」の段落。OID は数字で書く（MIB の名前は使えない） |
| Step 4 | 4.1.5.15 スコープを作成する、4.1.5.17 スコープへノードを割当てる | ― |

### マニュアルに無い作業

| どこで | 作業 | 理由 | 本番では |
|---|---|---|---|
| 準備 | 監視用のブリッジ `vmbr31` を作り、CML の中にもブリッジ `bridge1` を作る | CML の中の機器と、マネージャーの監視用の NIC を、同じ閉じたネットワークに置くため（ラボの都合） | 監視用のネットワークはネットワークの担当者が用意する。マネージャーに NIC を足し、IP をもらう |
| 準備 | `setup-manager.sh` でマネージャーを自動で作る | 1本目の Step 1・2 と同じ作業なので省く | マネージャーの構築手順（1本目）どおりに行う |
| Step 2・4 | Cisco IOS に SNMP・Syslog・トラップの設定をする | 機器側の設定は、Hinemos のマニュアルの範囲外 | 機器の担当者に、送信先の IP・SNMPv3 のユーザーとパスワード・送信元のインターフェースを依頼する（パラメータシートに書く） |
| Step 2 | `snmpwalk`・`snmpget` で OID を調べる | SNMP 監視には、監視する値の OID（数字の住所）が要る | 同じことをする。機器のメーカーの MIB の資料も見る |
| Step 3・4 | インターフェースを `shutdown` して試す | 監視が動くことを試すため | 本番の機器では、作業の許可を取り、使っていないポートで行う |
| Step 5 | `break.sh` と `nw-trouble.yaml` で障害を仕込む | 切り分けの練習 | しない |

## 構成

```mermaid
flowchart LR
  PC["作業PC<br>ブラウザ・Tera Term"] --> H["Proxmox ホスト<br>（踏み台）"]
  PC --> CML
  H --- V30["vmbr30（管理用）<br>172.30.0.0/24"]
  V30 --- M["VM 951 hinemos-mgr<br>eth0 172.30.0.40<br>eth1 172.31.0.40"]
  V30 --- D["VM 959 lab-dl<br>172.30.0.49"]
  M --- V31["vmbr31（監視用）<br>172.31.0.0/24<br>ホストにはアドレスなし"]
  V31 --- CML
  subgraph CML["VM 9100 cml"]
    E["外部接続<br>bridge1"] --- SW1["SW1<br>Vlan1 172.31.0.12"]
    SW1 -- "E0/1 - E0/0" --- R1["R1<br>E0/0 172.31.0.11"]
    SW1 -- "E0/2 - E0/1<br>（試しに落とす線）" --- R1
  end
```

| VM・機器 | 役割 | インターネット |
|---|---|---|
| hinemos-mgr | Hinemos マネージャーと Web クライアント。**NIC が2つ**（eth0 = 管理用、eth1 = 監視用） | 出られない |
| lab-dl | パッケージをそろえるダウンロード用 | 出られる |
| R1（iol-xe） | 監視されるルーター。手順どおりに設定する | ― |
| SW1（ioll2-xe） | 監視されるスイッチ。**自分で組み立てて**設定する | ― |

`vmbr31` には、ホストのアドレスも NAT もありません。つながっているのはマネージャーの eth1 と CML の機器だけで、ここから外には出られません。

今回の通信は、次の3つです。**矢印の先**で、受け入れる設定が要ります。

```mermaid
flowchart LR
  M["マネージャー<br>172.31.0.40"] -- "161/udp<br>SNMP の問い合わせ" --> N["R1・SW1"]
  N -- "514/udp<br>Syslog" --> M
  N -- "162/udp<br>SNMP トラップ" --> M
```

マネージャーの 514/udp と 162/udp は、1本目で開けてあります（`setup-manager.sh` も同じように開けます）。機器の側は、SNMP の問い合わせを**どこから受けるか**を、アクセスリストで絞ります。

## 環境の準備

### 準備1：前回の環境が残っていないか確かめる

**Proxmox の Shell**

```bash
# 前回の VM（941〜949）が無いことを確かめる（9000・9010・9100 は残っていてよい）
qm list
```

941〜949 が残っていれば、前回の撤去（`/root/labs/202612-hinemos-agent-linux` で `bash destroy.sh`）を先に行います。

### 準備2：監視用のネットワークを作り、CML につなぐ

**① Proxmox の Shell**

```bash
# このハンズオンのフォルダを作って移動する
mkdir -p /root/labs/202612-hinemos-network && cd /root/labs/202612-hinemos-network
# スクリプトをまとめて取ってくる
for f in vars.sh setup-monitor-net.sh remove-monitor-net.sh create.sh setup-manager.sh collect-packages.sh install-manager.sh break.sh destroy.sh; do curl -fsSLO https://raw.githubusercontent.com/koikoi1998/koikoi-blog-20260723/main/envs/202612-hinemos-network/$f; done
# 今あるブリッジを表示する（vmbr31 と 172.31.0.0/24 が使われていないこと）
ip -br addr show type bridge
# 監視用のブリッジ vmbr31 を作り、CML の VM に2つ目の NIC としてつなぐ
bash setup-monitor-net.sh
# CML を起動する
qm start 9100
```

結果の例：

```
バックアップ: /etc/network/interfaces.bak-20261231-100000
vmbr31: 作成
VM 9100 の net1: vmbr31 につないだ
==> 確認
vmbr31           UNKNOWN        aa:bb:cc:dd:ee:ff <BROADCAST,MULTICAST,UP,LOWER_UP>
net0: virtio=BC:24:11:xx:xx:xx,bridge=vmbr0
net1: virtio=BC:24:11:yy:yy:yy,bridge=vmbr31
```

`vmbr31` がすでにある、または `172.31.0.0/24` がホストで使われている場合、スクリプトは何も変えずに止まります。その場合は `vars.sh` の `MON_BRIDGE`・`MON_NET` を変えます（このときは、記事の `172.31.0.x` もすべて読み替えます）。

**② CML の Cockpit（作業PC のブラウザ）**

CML の中にもブリッジを作り、2つ目の NIC をそこに入れます。手順は CML の管理者ガイドの「Adding L2 Bridge External Connectors」と同じです。

1. `https://＜CMLのIP＞:9090` を開き、`sysadmin` でログインする
2. 左の「Networking」を開き、「Interfaces」に **今まで無かった NIC**（`ens19` のような名前）が増えていることを確かめる
3. 「Add Bridge」を押し、名前を `bridge1` にする。**ポートはまだ選ばずに**「Apply」を押す
4. 一覧の `bridge1` を開き、「IPv4」の「Automatic (DHCP)」を押して、方式を「Disabled」にし、スイッチをすべてオフにして「Apply」を押す
5. 同じく「IPv6」の方式を「Ignore」にして「Apply」を押す
6. 「Ports」の「＋」を押して、手順2の NIC を選ぶ。NIC が無効になっていたら有効にする

ブリッジにアドレスを付けないのは、CML のサーバー自身が監視用のネットワークに顔を出す必要が無いからです。CML は、機器の線をこのブリッジにつなぐだけです。

**③ CML の Web 画面（作業PC のブラウザ）**

1. `https://＜CMLのIP＞` に `admin` でログインする
2. 「Tools」→「System Administration」→「External Connectors」を開く
3. 「Device Name」が `bridge1` の行があることを確かめる。「Label」も `bridge1` にしておく（違っていたら押して書き換え、「Save」）

このページを開いたときに、CML が新しいブリッジを見つけて一覧に加えます。

### 準備3：VM を2台作り、マネージャーを入れる

**Proxmox の Shell**

```bash
# このハンズオンのフォルダに移動する
cd /root/labs/202612-hinemos-network
# CI_PASSWORD（コンソールログイン用）を変更する
nano vars.sh
# VM を作って起動する（5分ほど）
bash create.sh
# 1本目の Step 1・2 をまとめて実行する（10〜15分）
bash setup-manager.sh
```

`create.sh` の最後に `完了。続けて bash setup-manager.sh を実行してください。`、`setup-manager.sh` の最後に次のように出れば完了です。

```
...
80/tcp 514/tcp 162/udp 514/udp
完了。マネージャーの起動には1〜2分かかります。
Web 画面が応答するのを待っています（最大3分）...... → OK
完了。作業PC のブラウザで Web 画面を開き、初期パスワードを変えてください。
```

### 準備4：Tera Term で接続し、Web 画面に入る

1. Tera Term で `TERATERM_lab.ini` を読み込み、「設定」→「SSH転送」に次の2つがあることを確かめる（前回までに追加済み。前回の 42022・43022・49022 は使わないので、消してもよい）

| ローカルのポート | リッスン | リモート側ホスト | ポート | 行き先 |
|---|---|---|---|---|
| 41022 | 127.0.0.1 | 172.30.0.40 | 22 | hinemos-mgr の SSH |
| 41080 | 127.0.0.1 | 172.30.0.40 | 80 | Hinemos の Web 画面 |

2. **Tera Term 1**：Proxmox ホストに root で SSH 接続する（踏み台。開いたままにする）
3. **Tera Term 2**：`127.0.0.1` の `41022` に、ユーザー `labadmin`・鍵 `lab_ed25519` で接続する（hinemos-mgr）
4. 作業PC のブラウザで `http://127.0.0.1:41080/` を開き、ユーザー `hinemos`・パスワード `hinemos` でログインして、パスワードを変える
5. 「監視設定」パースペクティブの「監視設定[通知]」で、イベント通知 `EVENT-ALL` を作る（重要度変化後の初回通知 `1`、情報・警告・危険・不明をすべてチェック）

> VM を作り直したので、Tera Term でホスト鍵の警告が出ることがあります。上書きして接続します。

## Step 1：マネージャーの2つの NIC を確かめる

### やること

**hinemos-mgr**

```bash
# NIC ごとのアドレスを表示する
ip -br addr
# 経路を表示する（どの宛先を、どの NIC から送るか）
ip route
# ファイアウォールの区分（ゾーン）と、そこに入っている NIC を表示する
sudo firewall-cmd --get-active-zones
# 開いているポートを表示する
sudo firewall-cmd --list-ports
# Hinemos が Syslog とトラップを待ち受けているアドレスを表示する
sudo ss -lunp | grep -E ':(514|162) '
```

### 期待される結果

```
lo               UNKNOWN        127.0.0.1/8 ::1/128
eth0             UP             172.30.0.40/24 fe80::.../64
eth1             UP             172.31.0.40/24 fe80::.../64
172.30.0.0/24 dev eth0 proto kernel scope link src 172.30.0.40 metric 100
172.31.0.0/24 dev eth1 proto kernel scope link src 172.31.0.40 metric 101
public
  interfaces: eth0 eth1
80/tcp 514/tcp 162/udp 514/udp
UNCONN 0      0            0.0.0.0:514       0.0.0.0:*    users:(("java",pid=...,fd=...))
UNCONN 0      0            0.0.0.0:162       0.0.0.0:*    users:(("java",pid=...,fd=...))
```

NIC の名前（`eth0`・`eth1`）は、環境によって `ens18`・`ens19` のように違うことがあります。以降の手順では、**172.31.0.40 が付いている方**を「監視用の NIC」と読み替えます。

### 何が起きているか

- **どの NIC から送るかは、経路の表で決まります。** `172.31.0.0/24` は eth1 に直接つながっているので、マネージャーが R1（172.31.0.11）に SNMP で問い合わせるときは、eth1 から、送信元 `172.31.0.40` で送ります。機器の側から見えるマネージャーは `172.31.0.40` です。
- **監視用の NIC にはゲートウェイを付けません。** ゲートウェイ（`default` の経路）は1つのサーバーに1つが基本です。監視用のネットワークの先に別のネットワークがあるときは、ゲートウェイではなく、その宛先だけの経路を足します。
- **Hinemos は 514 と 162 を `0.0.0.0`（すべての NIC）で待ち受けています**（マニュアル 9.1.1.1.5.5・9.1.1.1.5.6 の `listen.address` の初期値）。2つの NIC は同じゾーン `public` に入っているので、開けたポートはどちらの NIC でも受け付けます。

## Step 2：R1 を起動し、SNMP・Syslog・トラップの送り先を設定する

### やること

**① CML の Web 画面**

1. 前回までのラボが残っていれば、「Stop」→「Wipe」→「Delete」で削除する
2. [nw-basics.yaml](https://raw.githubusercontent.com/koikoi1998/koikoi-blog-20260723/main/envs/202612-hinemos-network/nw-basics.yaml) を右クリックで保存し、「Import」する
3. 外部接続のノード `Hinemos-Monitor` を選び、ノードの設定で、つなぐ先が `bridge1` になっていることを確かめる（違っていたら選び直す）
4. 「Start」する
5. Tera Term で ＜CMLのIP＞ のポート 22 に接続し、`open /nw-basics/R1/0` で R1 に入る。**ウィンドウを増やして、SW1（`open /nw-basics/SW1/0`）にも接続する**

**② 監視用のネットワークがつながっていることを確かめる（R1）**

```
! マネージャーの監視用の NIC に届くか
ping 172.31.0.40
```

```
!!!!!
Success rate is 100 percent (5/5), round-trip min/avg/max = 1/1/2 ms
```

最初の1つが `.` になることがあります（相手の MAC アドレスを調べている間に1つ落ちる）。

**③ R1 に、監視の設定を入れる（R1）**

> `!` で始まる行は IOS のコメントです。日本語のコメントは、コンソールに貼ると文字化けすることがあります。**貼り付けた後にプロンプトを見て、`R1(config)#` のはずが `R1#` に戻っているなど、途中で設定モードから抜けていたら**、`configure terminal` からやり直し、`!` の行を除いて貼り付けます。

SNMP は、**認証と暗号化のある SNMPv3** を使います。この機器の IOS XE は、コミュニティ名だけで読み書きできる SNMPv1・v2c の設定を、初期状態（セキュアモード）では受け付けません。パスワードの `hinemos-auth-26`・`hinemos-priv-26` はラボ用の値です。

```
! 設定モードに入る
configure terminal
! SNMP の問い合わせを受けてよい相手（マネージャーの監視用の NIC だけ）
access-list 10 permit 172.31.0.40
! SNMPv3 のグループを作る（priv = 認証と暗号化の両方を求める、access 10 = 上のアクセスリストの相手だけ）
snmp-server group HINEMOS-GRP v3 priv access 10
! グループに入るユーザーを作る（認証は SHA、暗号化は AES 128 ビット）
snmp-server user hinemos HINEMOS-GRP v3 auth sha hinemos-auth-26 priv aes 128 hinemos-priv-26
! トラップの送り先（SNMPv3・認証と暗号化あり・ユーザー hinemos として送る）
snmp-server host 172.31.0.40 version 3 priv hinemos
! インターフェースの up / down をトラップで送る
snmp-server enable traps snmp linkdown linkup
! トラップの送信元のアドレスを、監視用のネットワークにいる Ethernet0/0 にそろえる
snmp-server trap-source Ethernet0/0
! Syslog の送り先
logging host 172.31.0.40
! 送る Syslog の重要度（informational = 6 まで、つまりほぼすべて）
logging trap informational
! Syslog の送信元のアドレスも、Ethernet0/0 にそろえる
logging source-interface Ethernet0/0
! 設定モードを抜ける
end
! 設定を保存する
write memory
```

各コマンドの意味と、アクセスリストとの組み合わせ方は、[補足01](/handson/202612-hinemos-network/notes/01-snmp-commands)にまとめています。

**④ 設定を確かめる（R1）**

```
! Syslog の送り先と、送る重要度
show logging | include Trap|172.31
! SNMP の設定のうち、グループ・送り先・アクセスリスト（ユーザーとパスワードは、ここには出ない）
show running-config | include snmp-server|access-list
! SNMPv3 のユーザーと、認証・暗号化の方式
show snmp user
! セキュアモードのままか（Secure と出る）
show system security mode
```

```
    Trap logging: level informational, 45 message lines logged
        Logging to 172.31.0.40  (udp port 514, audit disabled,
access-list 10 permit 172.31.0.40
snmp-server group HINEMOS-GRP v3 priv access 10
snmp-server trap-source Ethernet0/0
snmp-server enable traps snmp linkdown linkup
snmp-server host 172.31.0.40 version 3 priv hinemos

User name: hinemos
Engine ID: 800000090300AABBCC000100
storage-type: nonvolatile        active
Authentication Protocol: SHA
Privacy Protocol: AES128
Group-name: HINEMOS-GRP

System Security Mode : Secure
```

設定のどこかで `%Error:Insecure configurations are not permitted in secure mode.` と出たら、その行の内容をメモに貼ってください（機器の版によって、拒否される設定が増えることがあります）。

**⑤ マネージャーから SNMPv3 で値を取る（hinemos-mgr）**

```bash
# SNMPv3 で問い合わせるときの共通のオプション（ユーザー・認証の方式とパスワード・暗号化の方式とパスワード）
V3="-v3 -l authPriv -u hinemos -a SHA -A hinemos-auth-26 -x AES -X hinemos-priv-26"
# R1 のインターフェースの名前の一覧（末尾の数字が ifIndex。インターフェースの番号）
snmpwalk $V3 172.31.0.11 IF-MIB::ifDescr
# Ethernet0/1 の状態（ifIndex が 2 の場合。1 = up、2 = down）
snmpget $V3 172.31.0.11 IF-MIB::ifOperStatus.2
# 同じものを、Hinemos に書くための数字の OID で表示する
snmpget -On $V3 172.31.0.11 IF-MIB::ifOperStatus.2
# 認証のパスワードを間違えると、どうなるか
snmpget -v3 -l authPriv -u hinemos -a SHA -A wrong-pass-99 -x AES -X hinemos-priv-26 -t 2 -r 0 172.31.0.11 IF-MIB::ifOperStatus.2
# SNMPv2c（コミュニティ名 public）で問い合わせると、どうなるか
snmpget -v2c -c public -t 2 -r 0 172.31.0.11 IF-MIB::ifOperStatus.2
```

### 期待される結果

```
IF-MIB::ifDescr.1 = STRING: Ethernet0/0
IF-MIB::ifDescr.2 = STRING: Ethernet0/1
IF-MIB::ifDescr.3 = STRING: Ethernet0/2
IF-MIB::ifDescr.4 = STRING: Ethernet0/3
IF-MIB::ifDescr.5 = STRING: Null0
IF-MIB::ifOperStatus.2 = INTEGER: up(1)
.1.3.6.1.2.1.2.2.1.8.2 = INTEGER: up(1)
snmpget: Authentication failure (incorrect password, community or key)
Timeout: No Response from 172.31.0.11.
```

`Ethernet0/1` の ifIndex が `2` でない場合は、以降の `.2` を、表示された数字に読み替えます。**この OID（`.1.3.6.1.2.1.2.2.1.8.2`）を Step 3 で使うので、メモしておきます。**

### 何が起きているか

- **SNMPv3 では、コミュニティ名の代わりに、ユーザー・認証・暗号化を使います。** v2c のコミュニティ名は、パケットの中に平文で入っていて、途中で見られると誰でも同じ問い合わせができます。v3 は、パスワードそのものを送らずに「正しい相手か」を確かめ（認証）、中身も暗号化します。新しい IOS XE は、初期状態で v1・v2c を拒否するようになっています（`system mode insecure` で許可できますが、Cisco は勧めていません）。
- **断られ方の違いで、原因の場所が分かります。** パスワードが違うと、R1 は「認証に失敗した」と返事をするので、`Authentication failure` と出ます。v2c や、アクセスリストで許していない相手からの問い合わせには、R1 は返事をせずに捨てるので、`Timeout` になります。**返事があるなら経路は通っていて、設定の値が違う**と分かります。
- **`trap-source` と `logging source-interface` で、送信元のアドレスを固定しています。** ルーターは、送る先への経路が出ていくインターフェースのアドレスを、送信元に使います。インターフェースが増えたり経路が変わったりしても、Hinemos に登録した IP（`172.31.0.11`）から届くようにするためです。理由は Step 3 で分かります。
- **OID は、MIB という住所録の中の番号です。** `IF-MIB::ifOperStatus.2` は「IF-MIB の ifOperStatus（動作の状態）の、2番目のインターフェース」で、数字にすると `.1.3.6.1.2.1.2.2.1.8.2` です。Hinemos の SNMP 監視には、MIB の名前ではなく、数字の OID を書きます（マニュアル 5.1.4.13）。

## Step 3：R1 をノードに登録し、3つの監視を作る

### やること

**① ノードを登録する（Web 画面）**

「リポジトリ」パースペクティブの「リポジトリ[ノード]」で「作成」します。

1. 「IPアドレス」に `172.31.0.11` を入れ、SNMP の項目を次のようにする

| 項目 | 値 |
|---|---|
| ポート番号 | `161` |
| バージョン | `3` |
| セキュリティレベル | `auth_priv` |
| ユーザ名 | `hinemos` |
| 認証パスワード | `hinemos-auth-26` |
| 暗号化パスワード | `hinemos-priv-26` |
| 認証プロトコル | `SHA` |
| 暗号化プロトコル | `AES` |

2. 「デバイスサーチ」の「Search」を押す（マニュアル 4.1.5.2）
3. 自動で入った値を見てから、次を入力して「登録」する（SNMP の項目は上のまま）

| 項目 | 値 |
|---|---|
| ファシリティID | `R1` |
| ファシリティ名 | `R1` |
| プラットフォーム | `Network Equipment`（NW機器） |
| IPv4のアドレス | `172.31.0.11`（**監視用のネットワークのアドレス**） |
| ノード名 | `R1` |

デバイスサーチで、ノード名やインターフェース（NIC）の一覧が入ります。どの項目が埋まったかを見ておきます。

**② SNMPv3 のトラップを受ける準備をする（Web 画面・hinemos-mgr）**

ノードの SNMP の設定は、マネージャーから問い合わせるときに使います。**機器から届く SNMPv3 のトラップを読むための設定は、別にあります**（マニュアル 5.1.7.3・9.1.1.1.5.6）。「メンテナンス」パースペクティブの「メンテナンス[Hinemosプロパティ]」で、次の6つを「変更」します。

| プロパティ | 値 |
|---|---|
| `monitor.snmptrap.v3.user` | `hinemos` |
| `monitor.snmptrap.v3.security.level` | `auth_priv` |
| `monitor.snmptrap.v3.auth.protocol` | `SHA` |
| `monitor.snmptrap.v3.auth.password` | `hinemos-auth-26` |
| `monitor.snmptrap.v3.priv.protocol` | `AES` |
| `monitor.snmptrap.v3.priv.password` | `hinemos-priv-26` |

この6つは、マネージャーを再起動したときに読み込まれます。

**hinemos-mgr**

```bash
# マネージャーを再起動して、トラップの設定を読み込ませる
sudo systemctl restart hinemos_manager
# 動いていることを確かめる（active と出る）
systemctl is-active hinemos_manager
```

1〜2分たってから、Web 画面に入り直します。

**③ 監視を3つ作る（Web 画面）**

「監視設定」パースペクティブの「監視設定[一覧]」で「作成」し、次の3つを作ります。通知はすべて `EVENT-ALL`、書いていない項目は初期値のままです。

| 監視の種類 | 監視項目ID | スコープ | 間隔 | アプリケーション | 判定など |
|---|---|---|---|---|---|
| SNMP監視（数値） | `IF-R1` | `R1` | `1分` | `SNMP` | OID は Step 2 でメモしたもの（`.1.3.6.1.2.1.2.2.1.8.2`）、計算方法「何もしない」。情報 `1` 以上 `2` 未満、警告 `3` 以上 `8` 未満、それ以外は危険 |
| システムログ監視（文字列） | `SYSLOG-R1` | `R1` | （設定できない） | `SYSLOG` | 「判定」で2つ「追加」する。1つ目：パターンマッチ表現 `.*changed state to up.*`、条件に一致したら「処理する」、重要度「情報」。2つ目：`.*changed state to.*down.*`、「処理する」、重要度「危険」 |
| SNMPTRAP監視（トラップ） | `TRAP-R1` | `R1` | （設定できない） | `TRAP` | トラップ定義は追加しない。「未指定のトラップ受信時に通知する」をチェックし、重要度「警告」 |

`IF-R1` の判定の数字は、ifOperStatus の値です。`1` が up、`2` が down、`3`〜`7` は testing（試験中）や dormant（待機中）などの「どちらとも言えない」状態です。`2` はどちらの範囲にも入らないので「危険」になります。
**④ 動きを確かめる（R1）**

「監視履歴[ステータス]」で `IF-R1` が「情報」になってから（2分ほど）、R1 で次を実行します。

```
! 設定モードに入る
configure terminal
! 試しに落とすインターフェースに入る
interface Ethernet0/1
! 落とす
shutdown
! 設定モードを抜ける
end
```

2分ほど待って「監視履歴[イベント]」と「監視履歴[ステータス]」を見ます。そのあと、元に戻します。

```
! 設定モードに入る
configure terminal
! 落としたインターフェースに入る
interface Ethernet0/1
! 戻す
no shutdown
! 設定モードを抜ける
end
```

### 期待される結果

| 監視 | `shutdown` の後 | `no shutdown` の後 |
|---|---|---|
| `SYSLOG-R1` | すぐに「危険」のイベントが2件（`%LINK-5-CHANGED: ... changed state to administratively down` と `%LINEPROTO-5-UPDOWN: ... changed state to down`） | 「情報」のイベントが2件（`... changed state to up`） |
| `TRAP-R1` | すぐに「警告」のイベントが1件（linkDown。OID `.1.3.6.1.6.3.1.1.5.3`） | 「警告」のイベントが1件（linkUp。`.1.3.6.1.6.3.1.1.5.4`） |
| `IF-R1` | 次の監視（1分以内）で「危険」 | 次の監視で「情報」 |

`SYSLOG-R1` のイベントのメッセージは、たとえば次のようになっています。

```
45: *Dec 31 10:20:30.123: %LINK-5-CHANGED: Interface Ethernet0/1, changed state to administratively down
```

`configure terminal` を抜けるたびに出る `%SYS-5-CONFIG_I: Configured from console` は、どちらのパターンにも合わないので、イベントになりません。

### 何が起きているか

- **3つの経路で、気づくまでの速さが違います。** Syslog とトラップは、起きたその場で機器が送ってくるので、すぐにイベントになります。SNMP 監視は、マネージャーが問い合わせたときにしか分からないので、間隔（今回は1分）だけ遅れます。その代わり、**機器が送り損ねても、次の問い合わせで必ず気づけます。** Syslog もトラップも UDP なので、途中で失われても、機器もマネージャーも気づきません。
- **Hinemos は、届いた Syslog を、送信元の IP アドレスでノードに結び付けています。** マニュアル 5.1.3.3.12 には、Syslog の HEADER 部の HOSTNAME（ホスト名）で送信元のノードを探すとあります。ただし Cisco IOS が送る Syslog は、`<189>45: *Dec 31 10:20:30.123: %LINK-...` のように、RFC 3164 の HEADER（`Dec 31 10:20:30 R1`）の形になっていません。HEADER を読み取れないとき、Hinemos は**送信元の IP アドレスをホスト名の代わりに使い**、メッセージ全体を MSG 部として扱います。その IP を、ノードの「IPアドレス」と照らし合わせて、R1 だと判断しています。だから、Step 2 で送信元のアドレスを `172.31.0.11` に固定しました。
- **SNMPv3 のトラップは、Hinemos プロパティのユーザーとパスワードで読みます。** パスワードや方式が機器と違うと、トラップは NIC まで届いていても読めずに捨てられ、イベントになりません。そのとき、マネージャーのログ `/opt/hinemos/var/log/hinemos_manager.log` に `Message from 172.31.0.11/… not dispatched` という行が残ります。
- **トラップも、送信元の IP アドレスでノードを探します。** マニュアル 5.1.3.3.8 には、送信元の IP を書き換える装置（SNAT）を挟むと、SNMPTRAP 監視が正しく動かないと書かれています。どちらも、**ノードに登録した IP と、機器が送ってくる送信元の IP が同じであること**が前提です。

| 監視 | 値の取り方 | 向き | 届かなくなる原因 |
|---|---|---|---|
| SNMP監視（数値） | マネージャーが問い合わせる | マネージャー → 機器 161/udp | SNMPv3 のユーザー・パスワード・方式の違い、機器のアクセスリスト、途中のファイアウォール |
| システムログ監視 | 機器が送ってくる | 機器 → マネージャー 514/udp | 機器の送り先・重要度の設定、送信元の IP の違い、マネージャーのファイアウォール |
| SNMPTRAP監視 | 機器が送ってくる | 機器 → マネージャー 162/udp | 機器の送り先・トラップの種類の設定、送信元の IP の違い、Hinemos プロパティの SNMPv3 の値の違い、マネージャーのファイアウォール |

## Step 4：SW1 も設定し、スコープで監視する

### やること

**ここからは自分で組み立てます。** 次のようにしてください。

1. SW1 に、R1 と同じ監視の設定を入れる。送信元は、監視用のネットワークにいる `Vlan1`（172.31.0.12）にする
2. マネージャーから SW1 に `snmpwalk` を打ち、`Ethernet0/2` の ifIndex を調べる
3. SW1 をノードに登録する（デバイスサーチを使う）
4. スコープ `NW-DEVICES` を作り、`R1` と `SW1` を割り当てる
5. `NW-DEVICES` を対象にしたシステムログ監視 `SYSLOG-NW` と SNMPTRAP 監視 `TRAP-NW` を作る（設定は Step 3 と同じ）
6. SW1 の `Ethernet0/2` を見る SNMP 監視 `IF-SW1` を作る
7. Step 3 の `SYSLOG-R1` と `TRAP-R1` を無効にする（`IF-R1` はそのまま使う）
8. SW1 の `Ethernet0/2` を `shutdown` → `no shutdown` して、`SYSLOG-NW`・`TRAP-NW`・`IF-SW1` にイベントが出ることを確かめる

<details>
<summary>ヒント</summary>

- SW1 の設定は、R1 の③の `Ethernet0/0` を `Vlan1` に変えるだけです。
- SNMP 監視は、OID を1つしか書けません。**R1 の Ethernet0/1 と SW1 の Ethernet0/2 は ifIndex が違うかもしれない**ので、スコープでまとめずに、機器ごとに作ります。
- システムログ監視と SNMPTRAP 監視は、どの機器から届いても同じ判定でよいので、スコープでまとめられます。
- 監視の対象は、ノードではなくスコープを選べます（1本目の Step 5）。

</details>

<details>
<summary>答えを見る（自分で書いてから開く）</summary>

**① SW1**

```
! 設定モードに入る
configure terminal
! SNMP の問い合わせを受けてよい相手（マネージャーの監視用の NIC だけ）
access-list 10 permit 172.31.0.40
! SNMPv3 のグループを作る（認証と暗号化を求め、上のアクセスリストの相手だけに許す）
snmp-server group HINEMOS-GRP v3 priv access 10
! グループに入るユーザーを作る（R1 と同じユーザー名・パスワード）
snmp-server user hinemos HINEMOS-GRP v3 auth sha hinemos-auth-26 priv aes 128 hinemos-priv-26
! トラップの送り先（SNMPv3・認証と暗号化あり）
snmp-server host 172.31.0.40 version 3 priv hinemos
! インターフェースの up / down をトラップで送る
snmp-server enable traps snmp linkdown linkup
! トラップの送信元を Vlan1 にそろえる
snmp-server trap-source Vlan1
! Syslog の送り先
logging host 172.31.0.40
! 送る Syslog の重要度
logging trap informational
! Syslog の送信元も Vlan1 にそろえる
logging source-interface Vlan1
! 設定モードを抜ける
end
! 設定を保存する
write memory
```

**② hinemos-mgr**

```bash
# SNMPv3 の共通のオプション（Tera Term を開き直したときは、もう一度実行する）
V3="-v3 -l authPriv -u hinemos -a SHA -A hinemos-auth-26 -x AES -X hinemos-priv-26"
# SW1 のインターフェースの名前の一覧（Ethernet0/2 の ifIndex を見る）
snmpwalk $V3 172.31.0.12 IF-MIB::ifDescr
# Ethernet0/2 の状態を、数字の OID で表示する（ifIndex が 3 の場合）
snmpget -On $V3 172.31.0.12 IF-MIB::ifOperStatus.3
```

**③〜⑦ Web 画面**

| 設定 | 値 |
|---|---|
| ノード | ファシリティID・ファシリティ名・ノード名 `SW1`、プラットフォーム `Network Equipment`、IP `172.31.0.12`、SNMP の項目は R1 と同じ（v3・`auth_priv`・`hinemos`・SHA・AES）。デバイスサーチを使う |
| スコープ | 「リポジトリ[スコープ]」で `NW-DEVICES` を作り、「割当て」で `R1`・`SW1` |
| `SYSLOG-NW` | スコープ `NW-DEVICES`、ほかは `SYSLOG-R1` と同じ |
| `TRAP-NW` | スコープ `NW-DEVICES`、ほかは `TRAP-R1` と同じ |
| `IF-SW1` | スコープ `SW1`、OID は②の結果（`.1.3.6.1.2.1.2.2.1.8.3` など）、ほかは `IF-R1` と同じ |
| 無効にする | `SYSLOG-R1`・`TRAP-R1` を選んで「無効」 |

既存の監視を「コピー」して、監視項目ID とスコープだけ変えると早く作れます。

**⑧ SW1**

```
! 設定モードに入る
configure terminal
! 試しに落とすインターフェースに入る
interface Ethernet0/2
! 落とす
shutdown
! 2分ほど待ってから戻す
no shutdown
! 設定モードを抜ける
end
```

</details>

### 期待される結果

「監視履歴[イベント]」に、ファシリティID `SW1` の `SYSLOG-NW`（危険 → 情報）と `TRAP-NW`（警告）のイベントが出ます。「監視履歴[ステータス]」では、`IF-SW1` が「危険」になってから「情報」に戻ります。

SW1 の `Ethernet0/2` の先は R1 の `Ethernet0/1` なので、R1 の側も down になり、R1 のイベントも出ることがあります。どの機器のイベントかは、ファシリティID の列で見分けます。

### 何が起きているか

- **同じ判定でよい監視は、スコープにまとめると、機器が増えても監視を作り直さずに済みます。** 新しい機器はスコープに割り当てるだけです。
- **SNMP 監視のように、機器ごとに中身（OID）が違う監視は、まとめられません。** インターフェースの番号は機器によって違い、機器を再起動すると変わることもあります（Cisco では `snmp-server ifindex persist` で固定できます）。インターフェースの数が多いときは、デバイスサーチで取り込んだ NIC の一覧を使う、リソース監視の「デバイス別」の項目を使う方法もあります。

## Step 5：届かない監視を、経路ごとに切り分ける

### やること

障害を3つ仕込みます。**コマンドは示しません。** 表を埋め、1つ直すたびに、**予想 → 確かめたコマンドや画面 → 原因 → 直したこと**をメモに残します。

**① CML の Web 画面**

1. `nw-basics` を「Stop」する（同じ IP の機器が2組になるのを防ぐため。Wipe はしない）
2. [nw-trouble.yaml](https://raw.githubusercontent.com/koikoi1998/koikoi-blog-20260723/main/envs/202612-hinemos-network/nw-trouble.yaml) を右クリックで保存し、「Import」する（中身は答えなので、先に読まない）
3. 外部接続のノードのつなぐ先が `bridge1` になっていることを確かめて、「Start」する
4. Tera Term で `open /nw-trouble/R1/0`・`open /nw-trouble/SW1/0` に接続し直す

**② Proxmox の Shell**

```bash
# このハンズオンのフォルダに移動する
cd /root/labs/202612-hinemos-network
# マネージャー側にも障害を仕込む（中身は答えなので、先に読まない）
bash break.sh
```

機器が起動して3〜5分待ってから、次を確かめます。Hinemos の設定（ノード・監視）は、Step 4 のまま変えません。

| 確かめること | 最初 | 直した後 |
|---|---|---|
| `IF-R1` が「情報」 | | |
| `IF-SW1` が「情報」 | | |
| SW1 の `Ethernet0/2` を `shutdown` すると、SW1 の `SYSLOG-NW` のイベントが出る | | |
| R1 の `Ethernet0/1` を `shutdown` すると、R1 の `TRAP-NW` のイベントが出る | | |

各障害について、**機器の側の問題か、マネージャーの側の問題か**も書きます。

<details>
<summary>ヒント：考え方</summary>

- 「不明」は値が取れなかったという意味です（前回）。どの経路の監視が「不明」なのか、ほかの経路は動いているのかを、表で見比べます。
- 機器 → マネージャーの経路は、**マネージャーの NIC に届いているか**で前後に分けられます。届いていれば機器の側は正しく、マネージャーの中（ファイアウォール・Hinemos の設定）の問題です。マネージャーで `tcpdump` を使うと、ファイアウォールより手前で、届いたパケットを見られます。
- 機器の側は、`show logging` と `show running-config` で、送り先・送る重要度・アクセスリストを見ます。

</details>

### 期待される結果

表が埋まり、3つの障害を直せたら、答えを確かめます。`IF-SW1` は障害の無い比べる相手で、最初から「情報」のはずです。

<details>
<summary>R1 の SNMP 監視が「不明」になった原因（機器の側）</summary>

R1 のアクセスリストが、**マネージャーの管理用の NIC のアドレス（172.30.0.40）を許可していました**。マネージャーは監視用の NIC（172.31.0.40）から問い合わせるので、R1 は黙って捨てます。ユーザーとパスワードは合っています。

**hinemos-mgr**

```bash
# SNMPv3 の共通のオプション
V3="-v3 -l authPriv -u hinemos -a SHA -A hinemos-auth-26 -x AES -X hinemos-priv-26"
# R1 に問い合わせる（Authentication failure ではなく Timeout になる＝返事が無い）
snmpget $V3 -t 2 -r 0 172.31.0.11 IF-MIB::ifOperStatus.2
# SW1 には同じユーザーで問い合わせられる（マネージャーの側は正しい）
snmpget $V3 -t 2 -r 0 172.31.0.12 IF-MIB::ifOperStatus.3
```

**R1**

```
! SNMP の問い合わせを許す相手（172.30.0.40 になっている）
show access-lists 10
! 設定モードに入る
configure terminal
! 間違ったアクセスリストを消す
no access-list 10
! 監視用の NIC のアドレスで作り直す
access-list 10 permit 172.31.0.40
! 設定モードを抜ける
end
```

NIC が2つあるサーバーを相手にするときに、起きやすい間違いです。**相手が使う送信元は、相手の経路の表で決まります。** 機器に書くマネージャーのアドレスは、パラメータシートで「監視用」と明記しておきます。

</details>

<details>
<summary>SW1 の Syslog が届かなかった原因（機器の側）</summary>

SW1 の **Syslog を送る重要度が `critical`（2）** になっていました。インターフェースの down は `%LINK-5-CHANGED`（5 = notification）と `%LINEPROTO-5-UPDOWN`（5）なので、送られません。トラップは別の設定なので、届いています。

**hinemos-mgr**

```bash
# 監視用の NIC に Syslog が届いているかを見る（SW1 で shutdown している間。Ctrl+C で止める）
sudo tcpdump -ni eth1 udp port 514
```

何も表示されなければ、機器が送っていません。

**SW1**

```
! Syslog の送り先と、送る重要度（level critical になっている）
show logging | include Trap|172.31
! 設定モードに入る
configure terminal
! 送る重要度を戻す
logging trap informational
! 設定モードを抜ける
end
```

Cisco の重要度は、数字が小さいほど重く、`logging trap` に書いた重要度**まで**（その数字以下）を送ります。

| 数字 | 名前 | 例 |
|---|---|---|
| 2 | critical | |
| 3 | errors | `%LINK-3-UPDOWN`（インターフェースが up になったときなど） |
| 5 | notifications | `%LINK-5-CHANGED`、`%LINEPROTO-5-UPDOWN` |
| 6 | informational | |

本番では、機器が出すログをすべて送ると量が多いので、`warnings`（4）などに絞ることがあります。**監視したいメッセージの重要度が、送る範囲に入っているか**を、監視を作るときに確かめます。

</details>

<details>
<summary>R1 のトラップが届かなかった原因（マネージャーの側）</summary>

マネージャーの **ファイアウォールから 162/udp が外されていました**。R1 はトラップを送っていて、マネージャーの NIC にも届いていますが、ファイアウォールで捨てられ、Hinemos まで届きません。Syslog（514）は開いているので、`SYSLOG-NW` のイベントは出ます。

**hinemos-mgr**

```bash
# トラップが NIC に届いているかを見る（R1 で shutdown している間。Ctrl+C で止める）
sudo tcpdump -ni eth1 udp port 162
# 開いているポートを表示する（162/udp が無い）
sudo firewall-cmd --list-ports
# 162/udp を開け直す
sudo firewall-cmd --permanent --add-port=162/udp
# 反映する
sudo firewall-cmd --reload
```

`tcpdump` に `172.31.0.11.xxxxx > 172.31.0.40.162: ... V2Trap(...)` のような行が出るのに、Hinemos にイベントが出ない。この組み合わせは、「**NIC までは届いているが、マネージャーの中で止まっている**」というサインです。`tcpdump` は、ファイアウォールより手前でパケットを見ています。

</details>

### 何が起きているか

- **機器 → マネージャーの経路は、マネージャーの NIC を境に、前と後ろに分けて調べます。** NIC に届いていなければ、機器の設定か途中の経路を、届いていればマネージャーの中を調べます。境目で `tcpdump` を打つと、どちらの担当者に頼むべきかが決まります。
- **マネージャー → 機器の経路は、ほかの機器と比べます。** 同じユーザーで SW1 には問い合わせられるなら、マネージャーの側は正しく、R1 の側に原因があります。
- **3つの経路は、互いに独立しています。** 1つが止まっても、ほかは動き続けます。だから、どの監視が止まっていて、どれが動いているかの組み合わせで、原因の場所を絞れます。

## 撤去の前に：考えてみる問い

（🔍 は環境で確かめられる問い。撤去の前に取り組む）

まず何も見ずに自分の答えをメモに書き、そのあとで確かめたり調べたりします。

- 🔍 Hinemos のノード `R1` の「IPアドレス」を `172.31.0.99` に変えたら、`IF-R1`・`SYSLOG-NW`・`TRAP-NW` はそれぞれどうなるでしょうか。届いた Syslog とトラップは、どこに出るでしょうか（確かめたら、元に戻します）。
- 🔍 マネージャーは、514/udp と 162/udp を管理用の NIC（eth0）でも受け付けています。監視用の NIC だけで受けるには、何を変えればよいでしょうか。
- SNMP 監視の間隔が5分のとき、インターフェースが1分だけ down になってすぐ戻ったら、気づけるでしょうか。Syslog とトラップがあれば、SNMP 監視は要らないでしょうか。
- Syslog を UDP ではなく TCP で送ると、何がよくなり、何に気をつける必要があるでしょうか（マニュアル 2.2.9.2 の ※2 も見る）。
- 機器が何百台もあるとき、SNMPv3 のユーザー・送り先・送信元の設定と、Hinemos へのノードの登録を、どうやって漏れなく進めますか。

## 撤去

### VM を削除する

**Proxmox の Shell**

```bash
# このハンズオンのフォルダに移動する
cd /root/labs/202612-hinemos-network
# VM 2台・snippets・持ち出した tar を削除し、残っていないか表示する
bash destroy.sh
```

```
VM 951: 停止・削除
VM 959: 停止・削除
...
==> 確認（何も表示されなければ撤去完了）
```

「確認」の下に何も表示されなければ完了です。念のため、VM の一覧でも確かめます。

**Proxmox の Shell**

```bash
# 951・959 が無いことを確かめる（9000・9010・9100 は残っていてよい）
qm list
```

### CML のラボを削除し、CML を停止する

CML の画面で、`nw-basics` と `nw-trouble` のそれぞれについて、「Stop」→「Wipe」→「Delete」の順に実行します。ダッシュボードにラボが1つも無くなれば完了です。

**Proxmox の Shell**

```bash
# CML を停止する
qm shutdown 9100
```

### 残すもの

| 残すもの | 理由 |
|---|---|
| テンプレート 9010（Oracle Linux 9） | シリーズの次の回で使う |
| 内部ブリッジ `vmbr30` | シリーズの次の回で使う。不要になったら `envs/proxmox-nat/remove-nat-bridge.sh` で元に戻す |
| 監視用のブリッジ `vmbr31`、CML の VM の `net1`、CML の中の `bridge1` | シリーズの後の回で、ネットワーク機器をまた監視する。不要になったら、下の手順で元に戻す |
| ホスト用の鍵 `/root/.ssh/lab_hinemos` | シリーズの次の回で使う |

<details>
<summary>監視用のネットワークを元に戻す手順</summary>

1. CML を起動し、Cockpit（`https://＜CMLのIP＞:9090`）の「Networking」で `bridge1` を開き、「Delete」する
2. CML を停止する（`qm shutdown 9100`）
3. Proxmox の Shell で、次を実行する

**Proxmox の Shell**

```bash
# このハンズオンのフォルダに移動する
cd /root/labs/202612-hinemos-network
# CML の net1 を外し、vmbr31 を消して、残っていないか表示する
bash remove-monitor-net.sh
```

「確認」の下に何も表示されなければ完了です。

</details>
