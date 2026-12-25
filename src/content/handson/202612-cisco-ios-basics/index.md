---
title: "Cisco IOSの基本操作：VLANのネットワークを作り、SSHで管理する"
description: "前回 Linux で作った VLAN の構成を Cisco のルーターとスイッチで作り直し、SSH での管理・設定の保存・show コマンドでの切り分けまでを行う"
kind: handson
series: network
status: done
env: [proxmox]
tags: [network, cisco, ios, vlan, ssh, troubleshooting, cml]
pubDate: 2026-12-20
updatedDate: 2026-12-20
---

[前回のハンズオン](/handson/202612-vlan-trunk)では、VLAN とトランクを Linux のルーターと仮想スイッチで作りました。今回は**同じ構成を、Cisco のルーターとスイッチで作り直します**。仕組みはもう知っているので、新しく覚えるのは操作だけです。

サーバー構築の現場でも、スイッチの設定を見て「このポートの VLAN は合っているか」を確かめられると、ネットワーク担当者との話が早くなります。設定できることに加えて、**`show` コマンドで状態を読めること**を目指します。

## このハンズオンのゴール

- Cisco IOS のモードを行き来し、`?` と `show` で自分で調べながら設定できる
- VLAN・トランク・VLAN 間ルーティング・SSH を設定し、保存できる
- つながらないときに、`show` コマンドだけで原因を見つけられる

## 所要時間と費用

| 項目 | 目安 |
|---|---|
| 準備（初回だけ） | 約60分（ほとんどはダウンロードとコピーの待ち時間） |
| 本編（Step 1〜撤去） | 約80分 |
| 費用 | 0円（CML-Free を使う） |

**準備と本編は、別の日に分けられます。** 準備3まで終わったら、CML を停止しておけば大丈夫です。

## 前提知識

- [前回のハンズオン](/handson/202612-vlan-trunk)の内容（アクセスポート、トランク、サブインターフェース）

## 構成

```mermaid
flowchart TB
  PC[作業PC<br>ブラウザ・Tera Term] -->|HTTPS / SSH| CML
  subgraph CML["VM 9100 cml（Cisco Modeling Labs）"]
    R["R1（ルーター）<br>E0/0.10: 192.168.10.1<br>E0/0.20: 192.168.20.1<br>E0/0.99: 192.168.99.1"]
    S["SW1（スイッチ）<br>VLAN 99: 192.168.99.2"]
    A["PC-A<br>192.168.10.10"]
    B["PC-B<br>192.168.20.10"]
    R ==>|"E0/0 - E0/0<br>トランク VLAN 10,20,99"| S
    S ---|"E0/1 アクセス VLAN 10"| A
    S ---|"E0/2 アクセス VLAN 20"| B
  end
```

**CML（Cisco Modeling Labs）**は、Cisco の機器を仮想的に動かすためのソフトです。無料の CML-Free では、ルーターやスイッチを同時に5台まで動かせます。中で動く **IOL** は、本物の Cisco IOS XE を軽く動かせるようにしたものです。

VLAN 99 は機器の管理用です。前回は管理用の NIC を別に用意しましたが、今回は管理用の通信も VLAN で分けます。

## 環境の準備

### 準備1：CML のファイルをダウンロードする

1. [CML-Free の登録ページ](https://mkto.cisco.com/cml-free.html)で登録する。Cisco のアカウントが無ければ [id.cisco.com](https://id.cisco.com/) で作る
   - 会社に所属していない個人として登録する場合、会社名は `Self` と書ける。住所は郵便番号まで正しく入力しないと、ダウンロードできないことがある
2. [CML-Free のダウンロードページ](https://software.cisco.com/download/home/286193282/type/286326381/release/CML-Free)で、次の2つだけをダウンロードする（どちらもサイズが大きい）

| ファイル | 中身 |
|---|---|
| `cml2` で始まる `.ova` | CML 本体の VM |
| `refplat` で始まる `.iso` | ルーターやスイッチのイメージ集 |

### 準備2：Proxmox に CML の VM を作る

まず、OVA を置けるようにします。今の設定を見てから変更します。

**Proxmox の Shell**

```bash
# ストレージ local の、今の content を確認する
grep -A4 "^dir: local" /etc/pve/storage.cfg
# VM のディスクを置く local-lvm の空きを確認する（Available が 40GB = 約 42000000 以上）
pvesm status
```

`content` の行が `iso,vztmpl,backup,snippets`（順番は違ってよい）なら、`import` を足します。違う場合は、表示された値の後ろに `,import` を付けてください。

```bash
# local に、OVA を置く用途（import）を追加する
pvesm set local --content iso,vztmpl,backup,snippets,import
```

次に、Web 画面の左のツリーで **local** を選び、2つのファイルをアップロードします。

| 画面 | アップロードするファイル |
|---|---|
| 「ISO イメージ」→「アップロード」 | `refplat` で始まる `.iso` |
| 「インポート」→「アップロード」 | `cml2` で始まる `.ova` |

終わったら、VM を作ります。

**Proxmox の Shell**

```bash
# 作業フォルダを作って移動する
mkdir -p /root/labs/cml && cd /root/labs/cml
# スクリプトをダウンロードする
for f in vars.sh create-cml.sh destroy-cml.sh; do curl -fsSLO https://raw.githubusercontent.com/koikoi1998/koikoi-blog-20260723/main/envs/cml/$f; done
# 中身を読む（q で閉じる）
less create-cml.sh
# CML の VM（VMID 9100、メモリ 16GB）を作る
bash create-cml.sh
# 起動する
qm start 9100
```

`qm create` の中に、見慣れないオプションが2つあります。`--cpu host` は、CPU の仮想化機能を VM にも見せる設定です。CML は VM の中でさらに仮想の機器を動かすために使います。`--bios ovmf` は、従来の BIOS ではなく UEFI で起動する設定です。

### 準備3：CML の初期設定と動作確認

ルーターやスイッチのイメージが入った ISO は、`create-cml.sh` が VM の CD/DVD ドライブに取り付けています（物理サーバーに DVD を入れるのと同じです）。初期設定の前に、付いていることを確かめます。

**Proxmox の Shell**

```bash
# CD/DVD ドライブに入っている ISO を確認する
qm config 9100 | grep cdrom
# ISO が壊れていないか確認する（TYPE="iso9660" か TYPE="udf" と出れば、ISO として読めている）
blkid /var/lib/vz/template/iso/refplat*.iso
```

```
scsi1: local:iso/refplat-xxxxxxxx.iso,media=cdrom,size=...
/var/lib/vz/template/iso/refplat-xxxxxxxx.iso: ... LABEL="REFPLAT" TYPE="iso9660"
```

`blkid` で何も表示されない場合は、ISO が途中で切れている可能性があるので、ダウンロードとアップロードをやり直します。

**初期設定を進める**

Web 画面で VM 9100（cml）の「コンソール」を開くと、青い初期設定の画面が出ます。Tab キーで項目やボタンを移動し、スペースキーでチェックを切り替え、Enter で決定します。画面の順番は版によって変わることがあり、**下の表に無い画面は初期値のまま進めます**。

| 画面 | 選ぶこと・入力すること |
|---|---|
| 構成（出た場合） | Standalone |
| `Please attach the reference platform image DVD / ISO` | **`Continue anyway` は選ばない。** 下の「ISO が見つからないと表示されたとき」へ |
| `Select which optional services should be enabled` | **初期値のまま `Continue`。** `AuthRateLimiter`（ログインの連続失敗を制限する機能）だけにチェックが付いた状態にする。`OpenSSH`・`PATty`・`MCPServer` は今回使わない |
| System administrator account | CML のサーバー自体を管理するユーザー。名前は `sysadmin`、パスワードは自分で決める |
| Initial user account | **CML の画面と Tera Term で使うユーザー。** 名前は `admin`、パスワードは自分で決める |
| Network | DHCP |

ISO からイメージがコピーされます（約10分）。コピーが終わったら、2分ほど待ってから `Continue` を押します。最後に、コンソールに表示される URL の IP が **＜CMLのIP＞** です。

**ISO が見つからないと表示されたとき**

`qm config 9100 | grep cdrom` の行が `ide2` で始まっていないかを確認します。**CML の初期設定は、IDE の CD/DVD ドライブに入れた ISO を見つけられませんでした。** ISO が正常でも、`Retry` では進みません。VM を停止し、SCSI のドライブに付け替えます。

**Proxmox の Shell**

```bash
# CML を停止する（60秒で止まらなければ強制的に止める）
qm shutdown 9100 --timeout 60 --forceStop 1
# IDE の CD/DVD ドライブを外す（ISO ファイルは消えない）
qm set 9100 --delete ide2
# 同じ ISO を SCSI のドライブとして付ける
qm set 9100 --scsi1 "local:iso/$(basename /var/lib/vz/template/iso/refplat*.iso),media=cdrom"
# scsi1 の行だけが表示されることを確認する
qm config 9100 | grep cdrom
# 起動して、初期設定を最初からやり直す
qm start 9100
```

<details>
<summary>それでも見つからないとき・初期設定を終えてしまったとき</summary>

`Continue anyway` で初期設定を最後まで進め、あとからコピーします。コピーするまで、R1 も SW1 も起動できません。

1. `https://＜CMLのIP＞:9090`（CML のサーバーの管理画面）を開き、`sysadmin` でログインする（`admin` では入れない）
2. 管理者権限が制限されているという表示が出たら、解除してパスワードを入れる
3. 左の「CML2」を開き、「Maintenance」の「Copy Refplat ISO」を広げて、ボタンを押す
4. 終わるまで画面を閉じずに待つ（数分から、長いと1時間以上）

失敗しても完了と表示されることがあるので、このあと R1 と SW1 が実際に起動するかで確かめます。

</details>

**CML の画面にログインして、機器を起動する**

1. 作業PC のブラウザ（Chrome か Firefox）で `https://＜CMLのIP＞` を開く。証明書の警告は、自分で作ったサーバーなので続行する
2. 作った `admin` でログインする。画面の下に `OK (FREE-TIER)` と出ていればよい。ライセンスの登録は不要
3. [ios-basics.yaml](https://raw.githubusercontent.com/koikoi1998/koikoi-blog-20260723/main/envs/202612-cisco-ios-basics/ios-basics.yaml) を右クリックで保存し、ダッシュボードの「Import」から読み込む。開いたラボの「Start」で全部の機器を起動する

**Tera Term で機器のコンソールに接続する**

CML は SSH（22番）で、全部の機器のコンソールへの入口を用意しています。Tera Term で ＜CMLのIP＞ のポート 22 に、`admin` のパスワードで接続します。ポート転送は使いません。

```
consoles> list
consoles> open /ios-basics/R1/0
```

`open` の後は Tab キーで補完できます。Enter を押して `R1>` と出れば成功です。**同じように Tera Term を4つ開き、`SW1`・`PC-A`・`PC-B` にも接続します。** コンソールを抜けるときは `Ctrl + ]` です。PC-A と PC-B は、ユーザー名 `cisco`、パスワード `cisco` でログインします。

> **ここで R1 と SW1 が起動しない場合は、先へ進まずに中断します。** CML の正式な対応は Intel の CPU で、AMD では一部の機器が起動しないことがあります。CML の画面に出たエラーと、機器のコンソールの最後の表示を記録し、`qm shutdown 9100` で停止しておきます。

## Step 1：モードを行き来して、状態を見る

### やること

**R1**

```
! 特権モードに入る（プロンプトが > から # に変わる）
enable
! IF の一覧と状態を表示する
show ip interface brief
! 設定モードに入る
configure terminal
! Ethernet0/0 の設定モードに入る
interface Ethernet0/0
! 特権モードまで一気に戻る
end
! 今動いている設定を表示する（スペースで次のページ、q で終了）
show running-config
```

続けて `show ip ?` を手で打ちます。`?` を打った時点で、続きに使えるコマンドの一覧が表示されます。

> `!` で始まる行は IOS のコメントです。日本語のコメントは、コンソールに貼ると文字化けすることがあります。**貼り付けた後にプロンプトを見て、`R1(config)#` のはずが `R1#` に戻っているなど、途中で設定モードから抜けていたら**、`configure terminal` からやり直し、`!` の行を除いて貼り付けます。

### 期待される結果

```
R1#show ip interface brief
Interface              IP-Address      OK? Method Status                Protocol
Ethernet0/0            unassigned      YES manual administratively down down
Ethernet0/1            unassigned      YES manual administratively down down
```

### 何が起きているか

| プロンプト | モード | できること |
|---|---|---|
| `R1>` | ユーザーモード | 一部の表示だけ |
| `R1#` | 特権モード | すべての表示、保存、再起動 |
| `R1(config)#` | 設定モード | 機器全体の設定 |
| `R1(config-if)#` | IF の設定モード | その IF の設定 |

- `Status` は物理的な状態（L1）、`Protocol` は通信できる状態（L2）です。`administratively down` は故障ではなく、**設定で止めてある**（`shutdown`）という意味です。ルーターの IF は、使う前に `no shutdown` が要ります。
- コマンドは、区別できるところまで省略できます（`conf t`、`sh ip int br`）。Tab で補完もできます。
- 設定モードで `show` を使うときは、頭に `do` を付けます（`do show ip int br`）。
- 設定を消すには、**頭に `no` を付けて同じコマンドを打ちます**。

## Step 2：VLAN とルーティングを作る

### やること

**① SW1**

```
! 特権モードに入る（プロンプトが > から # に変わる）
enable
! 設定モードに入る
configure terminal
! VLAN 10 を作る
vlan 10
! VLAN に名前を付ける
 name CLIENT-A
! VLAN 20 を作る
vlan 20
! VLAN に名前を付ける
 name CLIENT-B
! VLAN 99 を作る
vlan 99
! VLAN に名前を付ける
 name MGMT
! Ethernet0/1 の設定モードに入る
interface Ethernet0/1
! どこにつながっているかをメモとして残す
 description to PC-A
! アクセスポートにする
 switchport mode access
! 所属する VLAN を 10 にする
 switchport access vlan 10
! Ethernet0/0 の設定モードに入る
interface Ethernet0/0
! どこにつながっているかをメモとして残す
 description to R1
! タグの方式を 802.1Q にする
 switchport trunk encapsulation dot1q
! 通す VLAN を 10,20,99 だけにする
 switchport trunk allowed vlan 10,20,99
! トランクポートにする
 switchport mode trunk
! 特権モードまで一気に戻る
end
```

**② R1**

```
! 特権モードに入る（プロンプトが > から # に変わる）
enable
! 設定モードに入る
configure terminal
! Ethernet0/0 の設定モードに入る
interface Ethernet0/0
! どこにつながっているかをメモとして残す
 description to SW1
! IF を有効にする
 no shutdown
! VLAN 10 用のサブインターフェースを作る
interface Ethernet0/0.10
! タグ 10 のフレームを受け持つ（IP より先に設定する）
 encapsulation dot1Q 10
! IP アドレスを付ける
 ip address 192.168.10.1 255.255.255.0
! 特権モードまで一気に戻る
end
```

PC-A で `ping -c 2 192.168.10.1` が通れば成功です。**ポートを設定した直後は、30秒ほど届きません。** スイッチがループが無いかを確かめている時間なので、少し待ってから試します。

**ここからは自分で組み立てます。** PC-B（192.168.20.10、SW1 の `Ethernet0/2`）が VLAN 20 で通信できるように、**SW1 と R1 の両方**を設定してください。ゲートウェイは 192.168.20.1 です。

<details>
<summary>答えを見る（自分で打ってから開く）</summary>

**SW1**

```
! 設定モードに入る
configure terminal
! Ethernet0/2 の設定モードに入る
interface Ethernet0/2
! どこにつながっているかをメモとして残す
 description to PC-B
! アクセスポートにする
 switchport mode access
! 所属する VLAN を 20 にする
 switchport access vlan 20
! 特権モードまで一気に戻る
end
```

**R1**

```
! 設定モードに入る
configure terminal
! VLAN 20 用のサブインターフェースを作る
interface Ethernet0/0.20
! タグ 20 のフレームを受け持つ（IP より先に設定する）
 encapsulation dot1Q 20
! IP アドレスを付ける
 ip address 192.168.20.1 255.255.255.0
! 特権モードまで一気に戻る
end
```

トランクには最初から VLAN 20 を許可してあるので、変更は要りません。

</details>

設定できたら、SW1 と R1 の状態を読みます。

**① SW1**

```
! VLAN と、所属するアクセスポートの一覧を表示する
show vlan brief
! トランクポートと、通している VLAN を表示する
show interfaces trunk
! どのポートの先に、どの MAC アドレスがいるかを表示する
show mac address-table
```

**② R1**

```
! ルーティングテーブルを表示する
show ip route
! ARP テーブルを表示する
show ip arp
```

### 期待される結果

PC-A から `ping -c 2 192.168.20.10` が通ります。

**SW1**（抜粋）

```
VLAN Name                             Status    Ports
---- -------------------------------- --------- -------------------------------
10   CLIENT-A                         active    Et0/1
20   CLIENT-B                         active    Et0/2
99   MGMT                             active

Port        Mode             Encapsulation  Status        Native vlan
Et0/0       on               802.1q         trunking      1

Port        Vlans allowed on trunk
Et0/0       10,20,99
```

**R1**（抜粋）

```
C        192.168.10.0/24 is directly connected, Ethernet0/0.10
L        192.168.10.1/32 is directly connected, Ethernet0/0.10
C        192.168.20.0/24 is directly connected, Ethernet0/0.20
```

### 何が起きているか

| 前回（Linux / Proxmox） | 今回（Cisco IOS） | 確認するコマンド |
|---|---|---|
| `tag=10` | `switchport access vlan 10` | `show vlan brief` |
| `trunks=10;20` | `switchport trunk allowed vlan 10,20` | `show interfaces trunk` |
| netplan の `eth1.10` | `interface Ethernet0/0.10` と `encapsulation dot1Q 10` | `show ip interface brief` |
| `net.ipv4.ip_forward = 1` | 不要（ルーターは最初から転送する） | `show ip route` |

- `show vlan brief` に、トランクの `Et0/0` は出ません。**一覧に無いポートは、トランクか別の VLAN にいる**と考えます。
- `show ip route` の `C` は「直接つながっているネットワーク」です。IF に IP を付けて、その IF が動いた時点で自動で入ります。**IF が落ちると経路も消えます。**

## Step 3：SSH で管理できるようにする

### やること

コンソールは、機器の前まで行ってケーブルをつなぐのと同じです。普段は SSH で管理するので、SW1 に管理用の IP と SSH を設定します。

**SW1**

```
! 設定モードに入る
configure terminal
! スイッチ自身の IP を付ける仮想の IF（SVI）に入る
interface Vlan99
! IP アドレスを付ける
 ip address 192.168.99.2 255.255.255.0
! IF を有効にする
 no shutdown
! 別のネットワークへ返事をするためのデフォルトルートを書く
ip route 0.0.0.0 0.0.0.0 192.168.99.1
! SSH の鍵の名前に使うドメイン名を決める（鍵を作る前に必要）
ip domain name lab.local
! SSH でログインするユーザーを作る
username admin secret LabUser-2026
! 特権モードに入るためのパスワードを決める
enable secret LabEnable-2026
! リモート接続（vty）の設定に入る
line vty 0 4
! 機器に登録したユーザーで認証する
 login local
! リモート接続を SSH だけに限る
 transport input ssh
! 特権モードまで一気に戻る
end
! SSH の鍵を作る（特権モードで実行する）
crypto key generate rsa general-keys modulus 2048
! SSH が有効か確認する（SSH Enabled と出る）
show ip ssh
```

**ここからは自分で組み立てます。** R1 にも次の2つを設定してください。

1. VLAN 99 のサブインターフェース（192.168.99.1/24）
2. SW1 と同じユーザーでの SSH

<details>
<summary>答えを見る（自分で打ってから開く）</summary>

```
! 設定モードに入る
configure terminal
! VLAN 99 用のサブインターフェースを作る
interface Ethernet0/0.99
! タグ 99 のフレームを受け持つ（IP より先に設定する）
 encapsulation dot1Q 99
! IP アドレスを付ける
 ip address 192.168.99.1 255.255.255.0
! SSH の鍵の名前に使うドメイン名を決める（鍵を作る前に必要）
ip domain name lab.local
! SSH でログインするユーザーを作る
username admin secret LabUser-2026
! 特権モードに入るためのパスワードを決める
enable secret LabEnable-2026
! リモート接続（vty）の設定に入る
line vty 0 4
! 機器に登録したユーザーで認証する
 login local
! リモート接続を SSH だけに限る
 transport input ssh
! 特権モードまで一気に戻る
end
! SSH の鍵を作る（特権モードで実行する）
crypto key generate rsa general-keys modulus 2048
```

デフォルトルートは要りません。返事をする相手のネットワーク（VLAN 10・20・99）は、すべて R1 に直接つながっているためです。

</details>

パスワードの設定で `SECURITY WARNING` と表示されますが、「より強いパスワードにするように」という警告で、設定は入っています。

IOS には SSH のクライアントも入っているので、SW1 から R1 に接続して確かめます。

**SW1**

```
! R1 に SSH で接続する（exit で戻る）
ssh -l admin 192.168.99.1
```

パスワードは `LabUser-2026`、その後の `enable` では `LabEnable-2026` です。

<details>
<summary>host key mismatch と表示されてつながらないとき</summary>

一度 SSH で接続した後に、R1 で鍵を作り直すと起きます。SW1 は、最初に接続したときの R1 の鍵を覚えていて、違う鍵になったので「別の機器にすり替わったかもしれない」と接続を止めています。鍵を作り直した覚えがあるなら、覚えている鍵を消してつなぎ直します。

```
! 覚えている R1 の鍵を消す
clear ip ssh pubkey server 192.168.99.1
! R1 に SSH で接続する（exit で戻る）
ssh -l admin 192.168.99.1
```

</details>

つながったら、R1 の中で隣の機器を調べます。

```
! 特権モードに入る（プロンプトが > から # に変わる）
enable
! 隣につながっている Cisco の機器を表示する
show cdp neighbors
! 隣の機器の IP や OS まで表示する
show cdp neighbors detail
! SSH を抜けて、元の機器に戻る
exit
```

### 期待される結果

```
Device ID        Local Intrfce     Holdtme    Capability  Platform  Port ID
SW1.lab.local    Eth 0/0           150             R S I  Linux Uni Eth 0/0
```

何も表示されないときは、R1 と SW1 の設定モードで `cdp run` を打ち、1分ほど待ちます。

### 何が起きているか

- **`interface Vlan99` は SVI と呼ばれる、スイッチの中の仮想の IF です。** スイッチの物理ポートには IP を付けず、管理用の IP は SVI に付けます。
- SVI は、**その VLAN が存在し、その VLAN を通すポートが1つ以上動いている**ときだけ up になります。「IP を付けたのに down のまま」のときは、まずここを疑います。
- `ip route 0.0.0.0 0.0.0.0 192.168.99.1` は、サーバーのデフォルトゲートウェイと同じ役割の**デフォルトルート**です。ルーティングが有効なスイッチ（`ip routing`）で使います。無効なスイッチでは、代わりに `ip default-gateway 192.168.99.1` と書きます。忘れると、同じネットワークの R1 からはつながるのに、**別のネットワークからだけつながらない**スイッチになります。
- `secret` はパスワードをハッシュで保存します。似たコマンドの `password` は、平文か、すぐ元に戻せる形で残るので使いません。
- **CDP は Cisco 独自、LLDP は標準規格**で、隣の機器の名前とポートを教え合います。構成図が無い現場で配線を調べるときに役立ちます。一方で、相手に機器の情報を渡すことにもなるので、外部につながるポートでは止めます。

## Step 4：設定を保存する

### やること

IOS の設定は、**打った瞬間に反映されますが、保存はされていません**。消えるところを実際に見ます。

**R1**

```
! 今の設定を、起動時に読まれる設定として保存する
copy running-config startup-config
```

`Destination filename [startup-config]?` と聞かれたら、そのまま Enter を押します。次に、**保存しない変更**を1つ加えます。

```
! 設定モードに入る
configure terminal
! 目印として、仮想の IF を1つ作る
interface Loopback0
! IP アドレスを付ける
 ip address 10.0.0.1 255.255.255.255
! 特権モードまで一気に戻る
end
! 動いている設定には入っている
show running-config | section Loopback0
! 起動時の設定には入っていない（何も表示されない）
show startup-config | section Loopback0
```

CML の画面で **R1 だけ**を「Stop」し、止まったら「Start」します（「Wipe」は保存した設定も消すので押しません）。起動したら `show ip interface brief` を見ます。

**SW1 の設定も、自分で保存しておいてください。**

### 期待される結果

R1 の `Loopback0` だけが消え、`Ethernet0/0.10`・`.20`・`.99` は残っています。

### 何が起きているか

| 設定 | 置き場所 | Linux で言うと |
|---|---|---|
| running-config | メモリ（今動いている設定） | `sysctl -w` や `ip` コマンドで変えた状態 |
| startup-config | NVRAM（起動時に読まれる設定） | `/etc/sysctl.d/` や netplan のファイル |

Linux では「ファイルに書いてから反映する」ことが多く、IOS では「**反映してから保存する**」順番です。保存を忘れると、次の停電や再起動で古い設定に戻ります。数か月後に起きるので、原因がわかりにくい障害になります。

逆に、**保存していなければ、再起動で変更前に戻せます**。現場では、変更して正常を確かめてから保存します。

## Step 5：引き継いだネットワークの障害を切り分ける

### やること

別の人が作った、同じ構成のネットワークを引き継いだとします。つながらないという連絡が来ました。**障害は3つあり、コマンドは示しません。**

1. CML の画面で、ラボ `ios-basics` を「Stop」する
2. [ios-trouble.yaml](https://raw.githubusercontent.com/koikoi1998/koikoi-blog-20260723/main/envs/202612-cisco-ios-basics/ios-trouble.yaml) を右クリックで保存し、「Import」して「Start」する（**中身は答えなので読まない**）
3. Tera Term で `/ios-trouble/R1/0`、`SW1`、`PC-A`、`PC-B` に接続し、1分ほど待つ

まず、最初の状態を調べてメモに書きます。

| 確認 | 最初 | 直した後 |
|---|---|---|
| PC-A → 自分のゲートウェイ（192.168.10.1） | | |
| PC-B → 自分のゲートウェイ（192.168.20.1） | | |
| PC-A → PC-B（192.168.20.10） | | |
| R1 → SW1 の管理用 IP（192.168.99.2） | | |
| PC-A → SW1 の管理用 IP（192.168.99.2） | | |

1つ直すごとに、**予想 → 確かめたコマンド → 原因 → 直したコマンド**をメモに残し、表を確認し直します。**先に `show` で原因を確かめてから、設定を変えてください。** 全部直ったら、設定を保存します。

<details>
<summary>ヒント：調べる順番</summary>

- 下の層から順に見ます。ポートは動いているか（L1）→ VLAN は合っているか（L2）→ IP とゲートウェイは合っているか（L3）
- 「届くもの」と「届かないもの」を比べて、違いがどこにあるかを考えます。R1 からは届くのに PC-A からは届かないなら、違いは「同じネットワークにいるかどうか」です。

</details>

<details>
<summary>ヒント：使うコマンド</summary>

`show ip interface brief`、`show vlan brief`、`show interfaces trunk`、`show ip route`、`show ip arp`、`show running-config`

</details>

### 期待される結果

3つとも直せたら、答えを確かめます。

<details>
<summary>PC-A がどこにも届かない原因</summary>

SW1 の `Ethernet0/1` が `shutdown` されていました。`show ip interface brief` で `administratively down` と表示されます。

```
! 設定モードに入る
configure terminal
! Ethernet0/1 の設定モードに入る
interface Ethernet0/1
! IF を有効にする
 no shutdown
! 特権モードまで一気に戻る
end
```

`down` だけならケーブルや相手側の問題、`administratively down` なら誰かが設定で止めています。現場では、**なぜ止めてあるのかを確認してから**開けます。

</details>

<details>
<summary>PC-B がゲートウェイに届かない原因</summary>

SW1 のトランクで、VLAN 20 が許可されていませんでした。`show interfaces trunk` の `Vlans allowed on trunk` が `10,99` になっています。

```
! 設定モードに入る
configure terminal
! Ethernet0/0 の設定モードに入る
interface Ethernet0/0
! 今の許可リストに、VLAN 20 を追加する
 switchport trunk allowed vlan add 20
! 特権モードまで一気に戻る
end
```

**`add` が重要です。** `add` を付けずに `switchport trunk allowed vlan 20` と打つと、追加ではなく置き換えになり、VLAN 10 と 99 が止まります。実際の現場でもよく起きる事故です。

</details>

<details>
<summary>PC-A から SW1 の管理用 IP に届かない原因</summary>

SW1 にデフォルトルートがありませんでした。`show ip route` で `Gateway of last resort is not set` と表示されます。PC-A からの ping は SW1 に届いていますが、SW1 は別のネットワークへの**返事の送り先**を知りません。同じネットワークの R1 には、直接返事ができるので届きます。

```
! 設定モードに入る
configure terminal
! 別のネットワークへ返事をするためのデフォルトルートを書く
ip route 0.0.0.0 0.0.0.0 192.168.99.1
! 特権モードまで一気に戻る
end
```

サーバーでも同じです。「同じセグメントからは届くのに、別のセグメントから届かない」なら、まず相手のデフォルトゲートウェイを疑います。

</details>

### 何が起きているか

- 最初の状態では、PC-A と PC-B はどちらも「ゲートウェイに届かない」ので、同じ障害に見えます。しかし、片方はポート（L1）、もう片方はトランク（L2）が原因でした。
- PC-A から SW1 に届かない原因は2つ重なっていて、1つ直しただけでは解決しません。**直しても症状が残るときは、直したことが間違いとは限らず、別の原因が隠れていることがあります。** だから、1つ直すごとに表を確認し直します。

## 撤去の前に：考えてみる問い

（🔍 は環境で確かめられる問い。撤去の前に取り組む）

まず何も見ずに自分の答えをメモに書き、そのあとで確かめたり調べたりします。「調べる前」と「調べた後」の答えは分けて残します。

- 🔍 SW1 の `interface Vlan99` は up なのに、`Ethernet0/0` を `shutdown` すると、`Vlan99` はどうなるでしょうか。理由も考えてください。
- 🔍 PC-B から `192.168.99.2`（SW1 の管理用 IP）に ping は通るでしょうか。通るとしたら、機器の管理という点で何が問題でしょうか。
- SSH で遠くのスイッチに接続し、トランクの設定を変えたところ、SSH が切れて二度とつながらなくなりました。何が起きたと考えられますか。現地に行かずに済むように、作業の前に何をしておけばよかったでしょうか。
- 前任者から引き継いだスイッチで `show running-config` と `show startup-config` の内容が違っていました。何が起きたと考えられ、次に何をしますか。

## 撤去

### ラボを削除する

CML の画面で、`ios-basics` と `ios-trouble` のそれぞれについて、「Stop」→「Wipe」→「Delete」の順に実行します。ダッシュボードにラボが1つも無くなれば完了です。

### CML を停止する

CML の VM は、テンプレートと同じように**次のハンズオンでも使うので残します**。メモリを 16GB 使うので、使わないときは停止しておきます。

**Proxmox の Shell**

```bash
# CML を停止する
qm shutdown 9100
# アップロードした OVA を削除して、空き容量を戻す
rm -v /var/lib/vz/import/cml2*.ova
# 確認（9100 が stopped）
qm list
# 確認（OVA が無い）
ls /var/lib/vz/import
```

次に使うときは `qm start 9100` で起動します。IP は変わることがあるので、VM のコンソールで確認します。

### CML を使わなくなったとき

<details>
<summary>CML を完全に削除する手順（今は実行しない）</summary>

```bash
cd /root/labs/cml
# CML の VM を、中のラボごと削除する
bash destroy-cml.sh
# 機器のイメージ集を削除する
rm -v /var/lib/vz/template/iso/refplat*.iso
# local の content を元に戻す
pvesm set local --content iso,vztmpl,backup,snippets
```

</details>
