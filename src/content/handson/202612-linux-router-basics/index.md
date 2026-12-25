---
title: "Linuxルーターで2つのネットワークをつなぎ、パケットの流れを目で見る"
description: "ルーターVM 1台とクライアントVM 2台をProxmox上に作り、「つながらない」を1つずつ直しながら、ARP・ルーティング・TTL・NATの動きをtcpdumpで確かめる"
kind: handson
series: network
status: done
env: [proxmox]
tags: [network, routing, arp, nat, tcpdump, linux]
pubDate: 2026-12-09
updatedDate: 2026-12-13
---

CCNA で覚えた「デフォルトゲートウェイ」「ARP」「ルーティングテーブル」「TTL」「NAT（PAT）」を、実際のパケットで確かめるハンズオンです。

わざと**つながらない状態から始めて、原因を1つずつ見つけて直していきます**。現場のネットワークトラブルの切り分けも、これと同じ手順です。

## このハンズオンのゴール

- 「同じネットワーク宛て」と「別のネットワーク宛て」で、ホストの動きがどう変わるかを、ARP とパケットで説明できる
- ルーターが転送するときに **MAC アドレスは書き換わり、IP アドレスは変わらない**ことを、自分のキャプチャで示せる
- 「行きは届くが帰りが届かない」状態を tcpdump で見つけ、どこを直せばよいか判断できる
- NAT（マスカレード）がなぜ必要か、戻りのパケットをどうやって元の宛先に戻しているかを説明できる

## 所要時間と費用

| 項目 | 目安 |
|---|---|
| 所要時間 | 約90分（初回だけ、テンプレート作成と SSH の準備に +20分） |
| 費用 | 0円（自宅の Proxmox のみ） |

## 前提知識

- IP アドレスとサブネットマスク（/24 が何を意味するか）
- Proxmox の Web 画面で VM のコンソールを開けること

## 構成

```mermaid
flowchart LR
  PC[作業PC<br>Tera Term] -- SSH --> R
  HR[ホームルーター<br>デフォルトGW] --- V0
  subgraph PVE[Proxmox]
    V0[vmbr0] --- R
    R[lab-router<br>eth0: DHCP<br>eth1: 192.168.10.1<br>eth2: 192.168.20.1]
    R --- VA[vmbr911<br>セグメントA<br>192.168.10.0/24]
    R --- VB[vmbr912<br>セグメントB<br>192.168.20.0/24]
    VA --- A[lab-client-a<br>192.168.10.10]
    VB --- B[lab-client-b<br>192.168.20.10]
  end
```

- **lab-router**：NIC を3枚持つ Ubuntu。外側（eth0）はホームルーターから DHCP で IP をもらい、内側の2つのセグメントにはそれぞれのゲートウェイになる IP を持たせる。
- **lab-client-a / b**：NIC 1枚の Ubuntu。IP とサブネットマスクだけを設定し、**デフォルトゲートウェイはわざと設定しない**。
- **vmbr911 / vmbr912**：物理 NIC につながっていない、Proxmox 内部だけのスイッチ。クライアントはこのスイッチにしかつながっていないので、作業PC からは直接届かない。ルーター経由で SSH する（踏み台）。

## このハンズオンで使うコマンドの対応表

Windows と Cisco IOS ではどのコマンドに当たるかも載せておきます。

| やりたいこと | Linux | Windows | Cisco IOS |
|---|---|---|---|
| IP アドレスを見る | `ip -br addr` | `ipconfig` / `Get-NetIPAddress` | `show ip interface brief` |
| ルーティングテーブルを見る | `ip route` | `route print` / `Get-NetRoute` | `show ip route` |
| ある宛先にどの経路が使われるか | `ip route get <IP>` | `Find-NetRoute -RemoteIPAddress <IP>` | `show ip route <IP>` |
| ARP テーブルを見る | `ip neigh` | `arp -a` / `Get-NetNeighbor` | `show ip arp` |
| デフォルトゲートウェイを追加 | `ip route add default via <GW>` | `route add 0.0.0.0 mask 0.0.0.0 <GW>` | `ip route 0.0.0.0 0.0.0.0 <GW>` |
| 経路をたどる | `tracepath` / `traceroute` | `tracert` | `traceroute` |
| ルーティング（転送）を有効化 | `sysctl net.ipv4.ip_forward=1` | `Set-NetIPInterface -Forwarding Enabled` | `ip routing`（L3スイッチ。ルーターは最初から有効） |
| NAT（PAT） | nftables の `masquerade` | RRAS の NAT | `ip nat inside source list 1 interface Gi0/0 overload` |
| パケットキャプチャ | `tcpdump` | `pktmon` / Wireshark | `monitor capture` / SPAN |

## コマンドブロックの読み方

- ブロックの上に、**どこで実行するか**（作業PC・Proxmox・lab-router・A・B）を書いています。
- `#` で始まる行は説明です。ブロックごとコピーして貼り付けても、`#` の行は無視されるのでそのまま実行できます（右上の「コピー」ボタンが使えます）。
- 手順に番号（①②③）があるときは、その順番で別々のウィンドウに入力します。

## 環境の準備

### 準備1：SSH の鍵を作る（初回のみ）

**作業PC の PowerShell** で、このハンズオン用の鍵を作ります。パスフレーズを聞かれたら、何も入れずに Enter を2回押します（検証用の鍵なので空で構いません）。

```powershell
# 鍵を置くフォルダを作る（既にあってもエラーにしない）
mkdir $HOME\.ssh -Force
# 鍵ペア（秘密鍵 lab_ed25519 と公開鍵 lab_ed25519.pub）を作る
ssh-keygen -t ed25519 -f $HOME\.ssh\lab_ed25519 -C lab
# 公開鍵の中身を表示する
Get-Content $HOME\.ssh\lab_ed25519.pub
```

最後のコマンドで表示された1行（`ssh-ed25519 AAAA... lab`）をコピーします。

次に、Proxmox の Web 画面 → ノード（左のツリーのノード名）→「Shell」を開き、公開鍵をファイルに保存します。1行目を実行すると入力待ちになるので、公開鍵を貼り付けて（Ctrl+Shift+V、うまくいかなければ右クリック → Paste）Enter、最後に Ctrl+D で入力を終えます。

**Proxmox の Shell**

```bash
# 次に入力した内容をファイルに書き込む（上書き）。貼り付け → Enter → Ctrl+D
cat > /root/lab_ed25519.pub
```

```bash
# 書き込めたか表示して確認（1行で表示されればOK）
cat /root/lab_ed25519.pub
```

### 準備2：cloud-init テンプレートを作る（初回のみ）

すべてのハンズオンで使い回す、Ubuntu 24.04 の VM テンプレートを作ります。

最初に、Proxmox ホストがインターネット上の名前を引けるか確認します。

**Proxmox の Shell**

```bash
# 名前を IP アドレスに変換できるか確認
getent hosts raw.githubusercontent.com
```

IP アドレスが表示されれば OK です。何も表示されない場合は、ホストに DNS サーバーが設定されていません。Web 画面の「ノード → システム → DNS」で、DNS サーバーにホームルーターの IP（と、予備に 8.8.8.8 など）を設定してから、もう一度確認してください（理由は[補足：Proxmox ホストで名前解決できなかった理由](/handson/202612-linux-router-basics/notes/02-proxmox-dns)）。

**Proxmox の Shell**

```bash
# 作業フォルダを作って移動
mkdir -p /root/labs/proxmox-template && cd /root/labs/proxmox-template
# スクリプトをダウンロード
curl -fsSLO https://raw.githubusercontent.com/koikoi1998/koikoi-blog-20260723/main/envs/proxmox-template/create-template.sh
# 中身を読み、先頭の VMID(9000)・ストレージ・ブリッジが自宅環境と合っているか確認（Ctrl+X で閉じる）
nano create-template.sh
```

```bash
# スクリプトを実行
bash create-template.sh
```

> ダウンロードしたスクリプトは root で動くので、**実行する前に必ず中身を読みます**。`nano` で開くのは値を直すためだけでなく、そのためでもあります。各コマンドとオプションの意味は[補足：準備で使ったコマンド](/handson/202612-linux-router-basics/notes/01-setup-commands)にまとめました。

期待される結果（最後の部分）：

```
完了: VMID 9000 (ubuntu-2404-cloudinit)
      VMID NAME                 STATUS     MEM(MB)    BOOTDISK(GB) PID
      9000 ubuntu-2404-cloudinit stopped    1024              10.00 0
```

> **何をしているか**：Ubuntu が配布している「クラウド用イメージ」（インストール済みのディスクイメージ）をダウンロードして VM のディスクとして取り込み、テンプレート化しています。cloud-init は、起動時にホスト名・ユーザー・SSH 鍵・IP アドレスなどを外から流し込む仕組みです。Proxmox の VM 設定の「Cloud-Init」タブに書いた値が、仮想 CD-ROM（`ide2`）経由で VM に渡されます。AWS の EC2 の「ユーザーデータ」も同じ仕組みです。詳しくは[補足：cloud-init の仕組み](/handson/202612-linux-router-basics/notes/10-cloud-init)。

### 準備3：このハンズオンの VM を作る

**Proxmox の Shell**

```bash
# 作業フォルダを作って移動
mkdir -p /root/labs/202612-linux-router-basics && cd /root/labs/202612-linux-router-basics
# 3つのファイルを順にダウンロード
for f in vars.sh create.sh destroy.sh; do curl -fsSLO https://raw.githubusercontent.com/koikoi1998/koikoi-blog-20260723/main/envs/202612-linux-router-basics/$f; done
# CI_PASSWORD を自分で決めたパスワードに変更する（Ctrl+O で保存、Ctrl+X で閉じる）
nano vars.sh
```

```bash
# 実行前に中身を読む（q で終了）
less create.sh
```

```bash
# ブリッジと VM 3台を作って起動
bash create.sh
```

3つのスクリプトが何をしているかは[補足：環境を作るスクリプトの中身](/handson/202612-linux-router-basics/notes/11-scripts)にまとめました。

期待される結果（最後の部分）：

```
==> 起動
...
完了。1〜2分待ってから、ルーターのコンソールでIPを確認してください:
  Web 画面 → VM 911 (lab-router) → Console → ubuntu でログイン → ip -4 -br addr show eth0
```

1〜2分待ってから、Web 画面で VM 911（lab-router）の「Console」を開き、`ubuntu` と `vars.sh` に設定したパスワードでログインして、ホームルーターからもらった IP を確認します。

**lab-router のコンソール**

```bash
# 外側の NIC（eth0）の IPv4 アドレスを短い形式で表示
ip -4 -br addr show eth0
```

```
eth0             UP             10.x.x.x/27 metric 100
```

ここに表示された IP（以降 **＜ルーターのIP＞** と書きます）をメモしたら、コンソールは `exit` で閉じて構いません。

> `ip addr` で見ると、eth0 には `altname enp0s18` という別名も表示されます。NIC の名前がどう決まるかは[補足：NIC の名前が eth0 になる理由](/handson/202612-linux-router-basics/notes/03-nic-names)にまとめました。

### 準備4：作業PC から Tera Term で SSH 接続する

Tera Term で3台に SSH 接続します。クライアント A・B は内部のスイッチにしかつながっていないので、作業PC から直接は届きません。そこで、**lab-router との SSH 接続の中にトンネルを通して**、A・B に届くようにします（SSH ポート転送）。

```mermaid
flowchart LR
  subgraph PC[作業PC]
    T1[Tera Term 1] 
    T2[Tera Term 2<br>127.0.0.1:10022 へ接続]
    T3[Tera Term 3<br>127.0.0.1:20022 へ接続]
  end
  T1 == SSH（トンネルを含む） ==> R[lab-router]
  T2 -.-> T1
  T3 -.-> T1
  R -.->|192.168.10.10:22| A[lab-client-a]
  R -.->|192.168.20.10:22| B[lab-client-b]
```

#### 4-1：ポート転送を設定する（初回のみ）

ルーターに接続する**前に**設定します（接続した後に設定しても、次の接続から有効になります）。

1. Tera Term を起動し、「新しい接続」の画面は「キャンセル」で閉じる
2. メニューの「設定」→「SSH転送」→「追加」で、次の2つを登録する

| ローカルのポート | リッスン | リモート側ホスト | ポート |
|---|---|---|---|
| 10022 | 127.0.0.1 | 192.168.10.10 | 22 |
| 20022 | 127.0.0.1 | 192.168.20.10 | 22 |

3. 「設定」→「設定の保存」で、**`TERATERM_lab.ini` という別のファイル名**で保存する

> **普段使いの TERATERM.INI には保存しません。** SSH 転送の設定は「接続先のサーバーに、192.168.10.10 への中継を頼む」という設定です。ハンズオン以外のサーバーに接続するときにもこの設定が読み込まれると、そのサーバーに意図しない中継を頼むことになるので、ハンズオン用の設定は別ファイルに分けておきます。次回からは「設定」→「設定の読み込み」で `TERATERM_lab.ini` を読み込んでから lab-router に接続します。

#### 4-2：3台に接続する

**Tera Term 1：lab-router**

1. 「設定」→「設定の読み込み」で `TERATERM_lab.ini` を読み込む（4-1 の直後なら不要）
2. 「ファイル」→「新しい接続」で、ホスト `＜ルーターのIP＞`、サービス「SSH」、TCPポート `22`
3. 初回は「セキュリティ警告」（known hosts に無い）が出るので「続行」
4. 「SSH認証」画面で、ユーザー名 `ubuntu`、「RSA/DSA/ECDSA/ED25519鍵を使う」を選び、「秘密鍵」ボタンで `C:\Users\＜ユーザー名＞\.ssh\lab_ed25519` を選ぶ（ファイルの種類を「すべてのファイル」にすると見える）。パスフレーズは空のまま「OK」

**Tera Term 2：lab-client-a**

Tera Term 1 を**開いたまま**、新しい Tera Term を起動し（`TERATERM_lab.ini` は読み込まない）、ホスト `127.0.0.1`、TCPポート `10022` で接続します。認証は Tera Term 1 と同じです。

**Tera Term 3：lab-client-b**

同じく、ホスト `127.0.0.1`、TCPポート `20022` で接続します。

それぞれのプロンプトが `ubuntu@lab-router`、`ubuntu@lab-client-a`、`ubuntu@lab-client-b` になっていれば成功です。

> 秘密鍵の読み込みでエラーになる場合は、Tera Term が古い可能性があります（ED25519 の OpenSSH 形式の鍵は Tera Term 5 系なら読めます）。エラーの画面の文言をメモに書いてください。

#### 4-3：ルーターに必要なツールを入れる

ルーターは外につながっているので apt が使えます。

**lab-router**

```bash
# パッケージ一覧を更新し、足りないツールを入れる（tcpdump と nftables は最初から入っているので、実際に入るのは conntrack だけ）
sudo apt-get update && sudo apt-get install -y tcpdump conntrack nftables
```

## Step 1：別のネットワーク宛ては、そもそも送信されない

### やること

**lab-client-a**

```bash
# 自分の IP アドレス
ip -br addr
# 自分のルーティングテーブル
ip route
# 同じセグメントのルーターへ 3回 ping
ping -c 3 192.168.10.1
# 別のセグメントの B へ 3回 ping
ping -c 3 192.168.20.10
```

### 期待される結果

```
$ ip -br addr
lo               UNKNOWN        127.0.0.1/8 ::1/128
eth0             UP             192.168.10.10/24 fe80::be24:11ff:fe0a:1010/64

$ ip route
192.168.10.0/24 dev eth0 proto kernel scope link src 192.168.10.10

$ ping -c 3 192.168.10.1
64 bytes from 192.168.10.1: icmp_seq=1 ttl=64 time=0.402 ms
...
3 packets transmitted, 3 received, 0% packet loss, time 2031ms

$ ping -c 3 192.168.20.10
ping: connect: Network is unreachable
```

同じセグメントにいるルーター（192.168.10.1）には届き、別のセグメントの B（192.168.20.10）には `Network is unreachable` で即座に失敗します。

### 何が起きているか

- `ip route` の1行は、**IP アドレスとサブネットマスクを設定しただけで自動的に作られた経路**です。`proto kernel` は「この経路はカーネル（OS の中核）が自動で作った」という印です。DHCP でもらった経路は `proto dhcp` と表示され、経路の出どころがわかります（`ip route add` で手で追加した経路は既定の `proto boot` になり、表示が省略されます。Step 2 で追加したデフォルトルートに proto が付いていないのはこのためです）。「192.168.10.0/24 宛てなら eth0 から直接届く」という意味で、Cisco の `show ip route` で `C`（connected）と表示されるものと同じです。
- ホストはパケットを送る前に、ルーティングテーブルで宛先を探します。192.168.20.10 はどの行にも一致せず、デフォルトルート（`default`）もないので、**OS がその場でエラーを返し、パケットは1つも送信されていません**。「タイムアウト」ではなく「即座にエラー」になるのは、この違いです。
- 「届かない」には、「送信すらされない」場合と「送信したが返事が来ない」場合があり、原因の場所がまったく違います。Windows の `ping` では、経路が無くて送信すらされないときは「転送に失敗しました。一般エラーです。」、送信したが返事が来ないときは「要求がタイムアウトしました。」と表示されます（詳しくは[補足：Windows の ping のメッセージの見分け方](/handson/202612-linux-router-basics/notes/08-windows-ping-messages)）。

## Step 2：デフォルトゲートウェイを設定する → ルーターまでは届く

### やること

**① lab-router**：キャプチャを始めます（`-e` は MAC アドレスも表示するオプション）。

```bash
# A 側の NIC（eth1）を流れる ARP と ICMP を、MAC アドレス付きで表示
sudo tcpdump -eni eth1 'arp or icmp'
```

**② lab-client-a**：デフォルトゲートウェイを設定し、ARP テーブルを一度空にしてから B に ping します。

```bash
# デフォルトゲートウェイを追加
sudo ip route add default via 192.168.10.1
# default の行が増えたか確認
ip route
# ARP テーブルを空にする（ARP を最初から観察するため）
sudo ip neigh flush dev eth0
# B へ 3回 ping
ping -c 3 192.168.20.10
# ARP テーブルを表示
ip neigh
```

**③ lab-router**：キャプチャを Ctrl+C で止めたら、転送の設定を確認します。

```bash
# パケット転送が有効か（1）無効か（0）
sysctl net.ipv4.ip_forward
```

### 期待される結果

lab-client-a：

```
$ ip route
default via 192.168.10.1 dev eth0
192.168.10.0/24 dev eth0 proto kernel scope link src 192.168.10.10

$ ping -c 3 192.168.20.10
PING 192.168.20.10 (192.168.20.10) 56(84) bytes of data.

--- 192.168.20.10 ping statistics ---
3 packets transmitted, 0 received, 100% packet loss, time 2049ms

$ ip neigh
192.168.10.1 dev eth0 lladdr bc:24:11:00:00:91 REACHABLE
```

lab-router（MAC アドレスは環境ごとに違います）：

```
listening on eth1, link-type EN10MB (Ethernet), snapshot length 262144 bytes
12:00:01.000000 bc:24:11:0a:10:10 > ff:ff:ff:ff:ff:ff, ethertype ARP (0x0806), length 42: Request who-has 192.168.10.1 tell 192.168.10.10, length 28
12:00:01.000210 bc:24:11:00:00:91 > bc:24:11:0a:10:10, ethertype ARP (0x0806), length 42: Reply 192.168.10.1 is-at bc:24:11:00:00:91, length 28
12:00:01.000400 bc:24:11:0a:10:10 > bc:24:11:00:00:91, ethertype IPv4 (0x0800), length 98: 192.168.10.10 > 192.168.20.10: ICMP echo request, id 3, seq 1, length 64
12:00:02.010000 bc:24:11:0a:10:10 > bc:24:11:00:00:91, ethertype IPv4 (0x0800), length 98: 192.168.10.10 > 192.168.20.10: ICMP echo request, id 3, seq 2, length 64
...

$ sysctl net.ipv4.ip_forward
net.ipv4.ip_forward = 0
```

> キャプチャを始めた直後に、`Request who-has ＜ホームルーターのIP＞ tell 192.168.10.10` や `Request who-has 8.8.8.8 tell 192.168.10.10` が1秒ごとに並ぶことがあります（実際に実施したときのログにも出ていました）。これは A の DNS の問い合わせです。A には Proxmox ホストの DNS 設定（ホームルーターと 8.8.8.8）が cloud-init で渡されていて、DNS の問い合わせを行う systemd-resolved は、送信に使う NIC を eth0 に固定しています。NIC を固定した通信で宛先への経路が見つからないと、Linux のカーネルは「宛先は同じネットワークにいるはず」とみなして、宛先そのものを ARP で探します。もちろん誰も答えないので、A がデフォルトゲートウェイを持つまで繰り返され、デフォルトゲートウェイを設定すると止まります。

今度は「送信すらされない」ではなく、送信はされたが返事がない、に変わりました。

### 何が起きているか

- **A が ARP で問い合わせているのは、B（192.168.20.10）ではなくゲートウェイ（192.168.10.1）の MAC アドレス**です。宛先が別のネットワークのとき、ホストは「パケットをゲートウェイに渡す」と判断し、ゲートウェイの MAC アドレスを調べます。
- その結果、ICMP のパケットは **宛先 MAC はルーター（bc:24:11:00:00:91）、宛先 IP は B（192.168.20.10）** になっています。L2（MAC）は「次に渡す相手」、L3（IP）は「最終的な宛先」を表している、というのがこの1行で見えます。
- ARP の Request は宛先 MAC が `ff:ff:ff:ff:ff:ff`（ブロードキャスト）で、セグメント内の全員に届きます。Reply はユニキャストで A にだけ返ります。
- パケットはルーターの eth1 までは届いていますが、`net.ipv4.ip_forward = 0` なので、**Linux は自分宛てでないパケットを転送せずに捨てます**。ホストとしての OS は、勝手に別のネットワークへパケットを中継してはいけないので、既定は無効です（RFC 1122）。Windows Server も既定では転送しません。Cisco のルーターは最初から転送が有効、L3 スイッチは `ip routing` で有効にします。

## Step 3：ルーターで転送を有効にする → B まで届くが、返事が来ない

### やること

**① lab-router**

```bash
# パケット転送を有効にする（再起動で元に戻る）
sudo sysctl -w net.ipv4.ip_forward=1
# B 側の NIC（eth2）を流れる ICMP を表示
sudo tcpdump -ni eth2 icmp
```

**② lab-client-b**

```bash
# B に届いた ICMP を表示
sudo tcpdump -ni eth0 icmp
```

> tcpdump はテンプレートの Ubuntu に最初から入っています。`tcpdump: eht0: No such device exists` のように表示されたら、NIC の名前の打ち間違いです。

**③ lab-client-a**

```bash
# B へ 3回 ping
ping -c 3 192.168.20.10
```

**④** lab-router と lab-client-b のキャプチャを Ctrl+C で止めます。

**⑤ lab-client-b**

```bash
# A 宛てのパケットをどの経路で送るか調べる
ip route get 192.168.10.10
```

### 期待される結果

```
【lab-client-a】
3 packets transmitted, 0 received, 100% packet loss, time 2042ms

【lab-router】eth2 のキャプチャ
12:05:01.000500 IP 192.168.10.10 > 192.168.20.10: ICMP echo request, id 4, seq 1, length 64
12:05:02.010500 IP 192.168.10.10 > 192.168.20.10: ICMP echo request, id 4, seq 2, length 64
12:05:03.020500 IP 192.168.10.10 > 192.168.20.10: ICMP echo request, id 4, seq 3, length 64

【lab-client-b】キャプチャ
12:05:01.000600 IP 192.168.10.10 > 192.168.20.10: ICMP echo request, id 4, seq 1, length 64
...

【lab-client-b】ip route get 192.168.10.10
RTNETLINK answers: Network is unreachable
```

ping はまだ失敗しますが、**リクエストは B まで届いています**。B から echo reply が1つも出ていません。

### 何が起きているか

- ルーターが eth1 で受け取ったパケットを、ルーティングテーブルに従って eth2 から送り出すようになりました（ルーターの `ip route` を見ると、2つのセグメントがどちらも connected で載っています）。
- B は返事を返そうとしますが、宛先の 192.168.10.10 は B から見ると別のネットワークで、B にはデフォルトゲートウェイがありません。Step 1 の A と同じで、**返事は送信すらされずに捨てられています**。
- **行きと帰りの経路は別々に決まります**。ネットワークのトラブルで一番多いパターンの1つが、この「片方向だけ届く」です。静的ルートを片側にしか入れていない、ファイアウォールが戻りだけ止めている、戻りが別の経路を通っている、などで起きます。
- 切り分け方は今やったとおりです。**経路上の各地点でキャプチャして、どこまで届いているかを確かめます**。「A から出ている → ルーターの eth1 に来ている → eth2 から出ている → B に届いている → B から返事が出ていない」と順に追えば、原因は B 側にあるとわかります。

## Step 4：B にもデフォルトゲートウェイを設定する → 疎通する

### やること

**① lab-client-b**

```bash
# B にもデフォルトゲートウェイを追加
sudo ip route add default via 192.168.20.1
```

**② lab-client-a**

```bash
# B への ping（TTL に注目）
ping -c 3 192.168.20.10
# ルーターへの ping（TTL を比べる）
ping -c 1 192.168.10.1
# B までの経路をたどる（-n は名前を引かない）
tracepath -n 192.168.20.10
```

続けて、**ルーターの両側で MAC アドレスがどう変わるか**を見ます。

**③ lab-client-a**：ping を出しっぱなしにします（最後に Ctrl+C で止める）。

```bash
# 止めるまで ping を送り続ける
ping 192.168.20.10
```

**④ lab-router**：A 側 → B 側の順に、2個ずつキャプチャします。

```bash
# A 側（eth1）で 2個だけキャプチャ
sudo tcpdump -eni eth1 -c 2 icmp
# B 側（eth2）で 2個だけキャプチャ
sudo tcpdump -eni eth2 -c 2 icmp
```

### 期待される結果

```
【lab-client-a】ping -c 3 192.168.20.10
64 bytes from 192.168.20.10: icmp_seq=1 ttl=63 time=0.689 ms
64 bytes from 192.168.20.10: icmp_seq=2 ttl=63 time=0.551 ms
64 bytes from 192.168.20.10: icmp_seq=3 ttl=63 time=0.573 ms

【lab-client-a】ping -c 1 192.168.10.1
64 bytes from 192.168.10.1: icmp_seq=1 ttl=64 time=0.311 ms

【lab-client-a】tracepath -n 192.168.20.10
 1?: [LOCALHOST]                      pmtu 1500
 1:  192.168.10.1                                          0.498ms
 1:  192.168.10.1                                          0.402ms
 2:  192.168.20.10                                         0.701ms reached
     Resume: pmtu 1500 hops 2 back 2
```

```
【lab-router】eth1（A → ルーター）
bc:24:11:0a:10:10 > bc:24:11:00:00:91, ethertype IPv4 (0x0800), length 98: 192.168.10.10 > 192.168.20.10: ICMP echo request, id 5, seq 8, length 64
bc:24:11:00:00:91 > bc:24:11:0a:10:10, ethertype IPv4 (0x0800), length 98: 192.168.20.10 > 192.168.10.10: ICMP echo reply, id 5, seq 8, length 64

【lab-router】eth2（ルーター → B）
bc:24:11:00:00:92 > bc:24:11:0b:20:10, ethertype IPv4 (0x0800), length 98: 192.168.10.10 > 192.168.20.10: ICMP echo request, id 5, seq 12, length 64
bc:24:11:0b:20:10 > bc:24:11:00:00:92, ethertype IPv4 (0x0800), length 98: 192.168.20.10 > 192.168.10.10: ICMP echo reply, id 5, seq 12, length 64
```

### 何が起きているか

- **IP アドレスは端から端まで同じ（192.168.10.10 → 192.168.20.10）なのに、MAC アドレスはルーターの前後で入れ替わっています**。eth1 側では「A → ルーターの eth1」、eth2 側では「ルーターの eth2 → B」です。ルーターは受け取ったフレームの L2 ヘッダーを捨て、出ていくインターフェースで ARP を引き直して、新しい L2 ヘッダーを付けて送り出しています。CCNA の「MAC はホップごとに変わり、IP は変わらない」の実物です。
- **TTL が 64 から 63 に減っています**。Linux はパケットを TTL=64 で送り、ルーターを1つ通るたびに1減ります。ルーター自身（192.168.10.1）への ping が ttl=64 なのは、ルーターを経由していないからです。ルーターは TTL を書き換えたので、IP ヘッダーのチェックサムも計算し直しています。
- TTL が 0 になったパケットは捨てられ、送信元に ICMP Time Exceeded が返ります。`tracepath`（Windows の `tracert`）は、TTL=1, 2, 3… と増やしながら送り、どこで Time Exceeded が返るかで経路を調べています。
- 現場で使える知識：Windows の既定の TTL は 128、Linux は 64、Cisco などのネットワーク機器は 255 です。返事の `ttl=125` を見れば「たぶん Windows で、3ホップ先」と見当がつきます。

## Step 5：A からインターネットへ出る → NAT がないと帰ってこない

### やること

**① lab-router**：外側（eth0）でキャプチャしておきます。

```bash
# 外側の NIC（eth0）を流れる ICMP を表示
sudo tcpdump -ni eth0 icmp
```

**② lab-client-a**

```bash
# インターネット上の IP へ 3回 ping
ping -c 3 1.1.1.1
```

**③ lab-router**：キャプチャを Ctrl+C で止めたら、NAT（マスカレード）を設定し、もう一度キャプチャを始めます。

```bash
# NAT 用のテーブルを作る
sudo nft add table ip nat
# 送信直前（postrouting）に処理するチェーンを作る
sudo nft add chain ip nat postrouting '{ type nat hook postrouting priority 100 ; }'
# eth0 から出ていく内側（192.168.x.x）の通信の送信元を、eth0 の IP に書き換える
sudo nft add rule ip nat postrouting oifname "eth0" ip saddr 192.168.0.0/16 masquerade
# 設定を確認
sudo nft list table ip nat
# もう一度キャプチャを始める
sudo tcpdump -ni eth0 icmp
```

**④ lab-client-a**

```bash
# もう一度 3回 ping
ping -c 3 1.1.1.1
```

**⑤ lab-router**：キャプチャを Ctrl+C で止め、ルーターが覚えている変換の対応表を見ます（④の ping から30秒以内に）。

```bash
# NAT の変換表（コネクショントラッキング）のうち、ICMP の分を表示
sudo conntrack -L -p icmp
```

### 期待される結果

NAT なし：

```
【lab-client-a】
3 packets transmitted, 0 received, 100% packet loss, time 2038ms

【lab-router】eth0
12:10:01.000000 IP 192.168.10.10 > 1.1.1.1: ICMP echo request, id 6, seq 1, length 64
12:10:02.010000 IP 192.168.10.10 > 1.1.1.1: ICMP echo request, id 6, seq 2, length 64
12:10:03.020000 IP 192.168.10.10 > 1.1.1.1: ICMP echo request, id 6, seq 3, length 64
```

NAT あり：

```
【lab-router】nft list table ip nat
table ip nat {
	chain postrouting {
		type nat hook postrouting priority srcnat; policy accept;
		oifname "eth0" ip saddr 192.168.0.0/16 masquerade
	}
}

【lab-client-a】
64 bytes from 1.1.1.1: icmp_seq=1 ttl=56 time=4.81 ms
...
3 packets transmitted, 3 received, 0% packet loss, time 2003ms

【lab-router】eth0
12:12:01.000000 IP ＜ルーターのIP＞ > 1.1.1.1: ICMP echo request, id 7, seq 1, length 64
12:12:01.004800 IP 1.1.1.1 > ＜ルーターのIP＞: ICMP echo reply, id 7, seq 1, length 64

【lab-router】conntrack -L -p icmp
icmp     1 27 src=192.168.10.10 dst=1.1.1.1 type=8 code=0 id=7 src=1.1.1.1 dst=＜ルーターのIP＞ type=0 code=0 id=7 mark=0 use=1
conntrack v1.4.8 (conntrack-tools): 1 flow entries have been shown.
```

（1.1.1.1 からの TTL はインターネット上の経路によって変わります）

### 何が起きているか

- NAT なしの場合、パケットは **送信元 192.168.10.10 のまま** ホームルーターへ出ていきます。ホームルーターは 192.168.10.0/24 というネットワークがルーターの先にあることを知らないので、1.1.1.1 からの返事（宛先 192.168.10.10）を lab-router に返せません。Step 3 と同じ「帰りの経路がない」問題が、今度はホームルーターで起きています。
- 直し方は2つあります。
  1. ホームルーターに「192.168.10.0/24 は lab-router 経由」という静的ルートを入れる（ホームルーターが対応していれば）。ただし、そのホームルーターがインターネットに出るとき、プライベート IP のままでは結局戻ってこないので、ホームルーター側の NAT 対象にも入っている必要があります。
  2. **lab-router で送信元を自分の IP に書き換える（NAT）**。ホームルーターから見ると、lab-router 自身が通信しているようにしか見えないので、返事は lab-router に戻ってきます。今回はこちらを使いました。
- `masquerade` は、**出ていくインターフェースの今の IP アドレスに送信元を書き換える** NAT です。複数のクライアントを1つの IP にまとめるので、CCNA の PAT（`overload`）と同じ動きです。DHCP で IP が変わっても追従できます。IP が固定なら、書き換え先を指定する `snat to <IP>` を使います。
- 戻ってきた返事（宛先＝ルーターの IP）を、どうやって A に戻しているかは、`conntrack -L` の1行にあります。前半の `src=192.168.10.10 dst=1.1.1.1` が元の通信、後半の `src=1.1.1.1 dst=＜ルーターのIP＞` が「この形で返事が来るはず」という予想です。返事がこの予想と一致したら、宛先を 192.168.10.10 に戻して A へ転送します。この表（コネクショントラッキング）は、ステートフルファイアウォールや AWS のセキュリティグループが「戻りの通信を自動で許可する」仕組みと同じものです。
- 自宅のホームルーターも、家の中の機器とインターネットの間で、まったく同じことをしています。つまり今の A の通信は、**lab-router とホームルーターで2回 NAT されています**。

## 撤去の前に：考えてみる問い

VM を消す前に取り組みます。

1. **まず何も見ずに、自分の言葉で答えをメモに書きます。** 思い出そうとすることそのものが、一番記憶に残る復習になります。
2. **🔍 の付いた問いは、今の環境で確かめます。** 予想と結果が違ったら、そこが一番の学びです。
3. そのあとで調べるのは構いません。「調べる前の答え」と「調べた後の答え」を分けて残しておくと、どこまで身に付いていたかが後でわかります。

- 🔍 NAT を設定した状態で A から B に ping すると、B から見た送信元は 192.168.10.10 と ＜ルーターのIP＞ のどちらでしょうか。理由も含めて、B（またはルーターの eth2）のキャプチャで確かめてみてください。
- 🔍 A のサブネットマスクを /16 に変えると、デフォルトゲートウェイがあっても B に届かなくなります。なぜでしょうか。A が ARP で誰の MAC アドレスを探すかを考えてから、確かめてみてください（`sudo ip addr del 192.168.10.10/24 dev eth0` の後に `sudo ip addr add 192.168.10.10/16 dev eth0` で変えられます。アドレスを消すとデフォルトゲートウェイも消えるので、`sudo ip route add default via 192.168.10.1` も入れ直します）。
- このハンズオンで設定した `ip route add`・`sysctl -w`・`nft add` は、VM を再起動するとすべて消えます。再起動しても残すには、それぞれどこに書けばよいでしょうか（ヒント：netplan、`/etc/sysctl.d/`、`/etc/nftables.conf`）。
- Windows Server で NIC を2枚持たせ（業務用と管理用など）、両方にデフォルトゲートウェイを設定すると、通信が不安定になることがあります。このハンズオンで見た「行きと帰りの経路」から、何が起きているか説明できますか。

## 撤去

### VM とブリッジを削除する

先に Tera Term の3つのウィンドウを閉じておきます。テンプレート（VMID 9000）は次のハンズオンでも使うので残ります。

**Proxmox の Shell**

```bash
# 作業フォルダに移動
cd /root/labs/202612-linux-router-basics
# VM 3台とブリッジ 2つを削除し、残っていないか確認
bash destroy.sh
```

期待される結果：

```
==> VM 911 を停止・削除
==> VM 912 を停止・削除
==> VM 913 を停止・削除
==> ブリッジ vmbr911 を削除
==> ブリッジ vmbr912 を削除

==> 確認（何も表示されなければ撤去完了）
```

### 撤去できたことを確認する

**Proxmox の Shell**

```bash
# VM の一覧
qm list
# ブリッジの一覧
ip -br link show type bridge
```

```
      VMID NAME                 STATUS     MEM(MB)    BOOTDISK(GB) PID
      9000 ubuntu-2404-cloudinit stopped    1024              10.00 0

vmbr0            UP             ...
```

911〜913 が無く、ブリッジが vmbr0 だけなら完了です。

### 作業PC について

- Tera Term の3つのウィンドウは閉じます。SSH 転送は lab-router との接続が開いている間だけ動くので、閉じれば中継も止まります。
- `TERATERM_lab.ini`（SSH 転送の設定）と鍵（`lab_ed25519`）は、次回以降も使うので残して構いません。
- **普段使いの TERATERM.INI に SSH 転送の設定を保存してしまった場合は**、TERATERM.INI を読み込んだ状態で「設定」→「SSH転送」から 10022 と 20022 の2行を削除し、「設定の保存」で上書きしておきます。

次に同じ IP（または 127.0.0.1:10022 など）で作り直した VM に接続すると、「known hosts リストのサーバー鍵と一致しません」という警告が出ます。SSH は、接続先のサーバーが前回と同じかどうかをサーバーの鍵で確かめていて、なりすましを検知するための警告です。今回は自分で VM を作り直したことが原因とわかっているので、「上書きして続行」を選んで構いません。**心当たりがないのにこの警告が出たときは、接続を中止します。**
