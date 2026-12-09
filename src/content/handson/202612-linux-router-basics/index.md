---
title: "Linuxルーターで2つのネットワークをつなぎ、パケットの流れを目で見る"
description: "ルーターVM 1台とクライアントVM 2台をProxmox上に作り、「つながらない」を1つずつ直しながら、ARP・ルーティング・TTL・NATの動きをtcpdumpで確かめる"
kind: handson
status: doing
env: [proxmox]
tags: [network, routing, arp, nat, tcpdump, linux]
pubDate: 2026-12-09
updatedDate: 2026-12-10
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
  PC[作業PC] -- SSH --> R
  HR[ホームルーター<br>デフォルトGW] --- V0
  subgraph PVE[Proxmox]
    V0[vmbr0] --- R
    R[lab-router<br>ens18: DHCP<br>ens19: 192.168.10.1<br>ens20: 192.168.20.1]
    R --- VA[vmbr911<br>セグメントA<br>192.168.10.0/24]
    R --- VB[vmbr912<br>セグメントB<br>192.168.20.0/24]
    VA --- A[lab-client-a<br>192.168.10.10]
    VB --- B[lab-client-b<br>192.168.20.10]
  end
```

- **lab-router**：NIC を3枚持つ Ubuntu。外側（ens18）はホームルーターから DHCP で IP をもらい、内側の2つのセグメントにはそれぞれのゲートウェイになる IP を持たせる。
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

## 環境の準備

### 準備1：SSH の鍵を作る（初回のみ）

作業PC の PowerShell で、このハンズオン用の鍵を作ります。パスフレーズを聞かれたら、何も入れずに Enter を2回押します（検証用の鍵なので空で構いません）。

```powershell
mkdir $HOME\.ssh -Force                                # 鍵を置くフォルダを作る（既にあってもエラーにしない）
ssh-keygen -t ed25519 -f $HOME\.ssh\lab_ed25519 -C lab # 鍵ペア（秘密鍵 lab_ed25519 と公開鍵 lab_ed25519.pub）を作る
Get-Content $HOME\.ssh\lab_ed25519.pub                  # 公開鍵の中身を表示する
```

最後のコマンドで表示された1行（`ssh-ed25519 AAAA... lab`）をコピーします。

次に、Proxmox の Web 画面 → ノード（左のツリーのノード名）→「Shell」を開き、公開鍵をファイルに保存します。`cat >` の後に貼り付けて（Ctrl+Shift+V、うまくいかなければ右クリック → Paste）、Enter、最後に Ctrl+D です。

```bash
cat > /root/lab_ed25519.pub   # 次に入力した内容をファイルに書き込む（上書き）
（ここに貼り付けて Enter → Ctrl+D で入力終了）
cat /root/lab_ed25519.pub     # 書き込めたか表示して確認（1行で表示されればOK）
```

### 準備2：cloud-init テンプレートを作る（初回のみ）

すべてのハンズオンで使い回す、Ubuntu 24.04 の VM テンプレートを作ります。Proxmox の Shell で実行します。

最初に、Proxmox ホストがインターネット上の名前を引けるか確認します。

```bash
getent hosts raw.githubusercontent.com   # 名前を IP アドレスに変換できるか確認
```

IP アドレスが表示されれば OK です。何も表示されない場合は、ホストに DNS サーバーが設定されていません。Web 画面の「ノード → システム → DNS」で、DNS サーバーにホームルーターの IP（と、予備に 8.8.8.8 など）を設定してから、もう一度確認してください（理由は[補足：Proxmox ホストで名前解決できなかった理由](/handson/202612-linux-router-basics/notes/02-proxmox-dns)）。

```bash
mkdir -p /root/labs/proxmox-template && cd /root/labs/proxmox-template   # 作業フォルダを作って移動
curl -fsSLO https://raw.githubusercontent.com/koikoi1998/koikoi-blog-20260723/main/envs/proxmox-template/create-template.sh   # スクリプトをダウンロード
nano create-template.sh   # 中身を読み、先頭の VMID(9000)・ストレージ・ブリッジが自宅環境と合っているか確認
bash create-template.sh   # スクリプトを実行
```

> ダウンロードしたスクリプトは root で動くので、**実行する前に必ず中身を読みます**。`nano` で開くのは値を直すためだけでなく、そのためでもあります。各コマンドとオプションの意味は[補足：準備で使ったコマンド](/handson/202612-linux-router-basics/notes/01-setup-commands)にまとめました。

期待される結果（最後の部分）：

```
完了: VMID 9000 (ubuntu-2404-cloudinit)
      VMID NAME                 STATUS     MEM(MB)    BOOTDISK(GB) PID
      9000 ubuntu-2404-cloudinit stopped    1024              10.00 0
```

> **何をしているか**：Ubuntu が配布している「クラウド用イメージ」（インストール済みのディスクイメージ）をダウンロードして VM のディスクとして取り込み、テンプレート化しています。cloud-init は、起動時にホスト名・ユーザー・SSH 鍵・IP アドレスなどを外から流し込む仕組みです。Proxmox の VM 設定の「Cloud-Init」タブに書いた値が、仮想 CD-ROM（`ide2`）経由で VM に渡されます。AWS の EC2 の「ユーザーデータ」も同じ仕組みです。

### 準備3：このハンズオンの VM を作る

```bash
mkdir -p /root/labs/202612-linux-router-basics && cd /root/labs/202612-linux-router-basics   # 作業フォルダを作って移動
for f in vars.sh create.sh destroy.sh; do   # 3つのファイルを順にダウンロード
  curl -fsSLO https://raw.githubusercontent.com/koikoi1998/koikoi-blog-20260723/main/envs/202612-linux-router-basics/$f
done
nano vars.sh     # CI_PASSWORD を自分で決めたパスワードに変更する
less create.sh   # 実行前に中身を読む（q で終了）
bash create.sh   # ブリッジと VM 3台を作って起動
```

期待される結果（最後の部分）：

```
==> 起動
...
完了。1〜2分待ってから、ルーターのコンソールでIPを確認してください:
  Web 画面 → VM 911 (lab-router) → Console → ubuntu でログイン → ip -4 -br addr show ens18
```

1〜2分待ってから、Web 画面で VM 911（lab-router）の「Console」を開き、`ubuntu` と `vars.sh` に設定したパスワードでログインして、ホームルーターからもらった IP を確認します。

```bash
ip -4 -br addr show ens18   # 外側の NIC の IPv4 アドレスを短い形式で表示
```

```
ens18            UP             10.x.x.x/27 metric 100
```

ここに表示された IP（以降 **＜ルーターのIP＞** と書きます）をメモしたら、コンソールは `exit` で閉じて構いません。

### 準備4：作業PC から SSH で入れるようにする

作業PC の PowerShell で SSH の設定ファイルを開きます。

```powershell
New-Item -ItemType File -Force $HOME\.ssh\config | Out-Null   # 設定ファイルを作る（既にあれば中身はそのまま）
notepad $HOME\.ssh\config                                       # メモ帳で開く
```

次の内容を貼り付けて保存します（`＜ルーターのIP＞` は書き換える）。

```
Host lab-router
  HostName ＜ルーターのIP＞
  User ubuntu
  IdentityFile ~/.ssh/lab_ed25519

Host lab-a
  HostName 192.168.10.10
  User ubuntu
  IdentityFile ~/.ssh/lab_ed25519
  ProxyJump lab-router

Host lab-b
  HostName 192.168.20.10
  User ubuntu
  IdentityFile ~/.ssh/lab_ed25519
  ProxyJump lab-router
```

`ProxyJump` は「まず lab-router に SSH で入り、そこを経由して目的の VM に入る」という設定です。クライアントは内部のスイッチにしかつながっていないので、ルーターを踏み台にします。現場でも、管理用ネットワークのサーバーには踏み台サーバー経由で入るのが一般的です。

**PowerShell のウィンドウを3つ開き**、それぞれで次を実行します。初回は「接続を続けますか」と聞かれるので `yes` と入力します。

```powershell
ssh lab-router   # ウィンドウ1：ルーターに SSH
ssh lab-a        # ウィンドウ2：ルーター経由で A に SSH
ssh lab-b        # ウィンドウ3：ルーター経由で B に SSH
```

最後に、ルーター（ウィンドウ1）で、後で使うツールが入っているかを確認し、足りないものを入れます。ルーターは外につながっているので apt が使えます。

```bash
sudo apt-get update && sudo apt-get install -y tcpdump conntrack nftables   # パッケージ一覧を更新し、3つのツールを入れる
```

以降、`[router]` `[A]` `[B]` は、どのウィンドウで実行するかを表します。

## Step 1：別のネットワーク宛ては、そもそも送信されない

### やること

```bash
[A] ip -br addr               # 自分の IP アドレス
[A] ip route                  # 自分のルーティングテーブル
[A] ping -c 3 192.168.10.1    # 同じセグメントのルーターへ 3回 ping
[A] ping -c 3 192.168.20.10   # 別のセグメントの B へ 3回 ping
```

### 期待される結果

```
$ ip -br addr
lo               UNKNOWN        127.0.0.1/8 ::1/128
ens18            UP             192.168.10.10/24 fe80::be24:11ff:fe0a:1010/64

$ ip route
192.168.10.0/24 dev ens18 proto kernel scope link src 192.168.10.10

$ ping -c 3 192.168.10.1
64 bytes from 192.168.10.1: icmp_seq=1 ttl=64 time=0.402 ms
...
3 packets transmitted, 3 received, 0% packet loss, time 2031ms

$ ping -c 3 192.168.20.10
ping: connect: Network is unreachable
```

同じセグメントにいるルーター（192.168.10.1）には届き、別のセグメントの B（192.168.20.10）には `Network is unreachable` で即座に失敗します。

### 何が起きているか

- `ip route` の1行は、**IP アドレスとサブネットマスクを設定しただけで自動的に作られた経路**です（`proto kernel`）。「192.168.10.0/24 宛てなら ens18 から直接届く」という意味で、Cisco の `show ip route` で `C`（connected）と表示されるものと同じです。
- ホストはパケットを送る前に、ルーティングテーブルで宛先を探します。192.168.20.10 はどの行にも一致せず、デフォルトルート（`default`）もないので、**OS がその場でエラーを返し、パケットは1つも送信されていません**。「タイムアウト」ではなく「即座にエラー」になるのは、この違いです。
- 「届かない」には、「送信すらされない」場合と「送信したが返事が来ない」場合があり、原因の場所がまったく違います。Windows でも、`ping` の結果が「宛先ホストに到達できません」か「要求がタイムアウトしました」かで、同じように区別できます。

## Step 2：デフォルトゲートウェイを設定する → ルーターまでは届く

### やること

まず、ルーターでキャプチャを始めます（`-e` は MAC アドレスも表示するオプション）。

```bash
[router] sudo tcpdump -eni ens19 'arp or icmp'   # ens19 を流れる ARP と ICMP を MAC 付きで表示
```

A にデフォルトゲートウェイを設定し、ARP テーブルを一度空にしてから B に ping します。

```bash
[A] sudo ip route add default via 192.168.10.1   # デフォルトゲートウェイを追加
[A] ip route                                     # default の行が増えたか確認
[A] sudo ip neigh flush dev ens18                # ARP テーブルを空にする（ARP を最初から観察するため）
[A] ping -c 3 192.168.20.10
[A] ip neigh                                     # ARP テーブルを表示
```

ルーターのキャプチャを Ctrl+C で止めたら、転送の設定を確認します。

```bash
[router] sysctl net.ipv4.ip_forward   # パケット転送が有効か（1）無効か（0）
```

### 期待される結果

A 側：

```
$ ip route
default via 192.168.10.1 dev ens18
192.168.10.0/24 dev ens18 proto kernel scope link src 192.168.10.10

$ ping -c 3 192.168.20.10
PING 192.168.20.10 (192.168.20.10) 56(84) bytes of data.

--- 192.168.20.10 ping statistics ---
3 packets transmitted, 0 received, 100% packet loss, time 2049ms

$ ip neigh
192.168.10.1 dev ens18 lladdr bc:24:11:00:00:91 REACHABLE
```

ルーター側のキャプチャ（MAC アドレスは環境ごとに違います）：

```
listening on ens19, link-type EN10MB (Ethernet), snapshot length 262144 bytes
12:00:01.000000 bc:24:11:0a:10:10 > ff:ff:ff:ff:ff:ff, ethertype ARP (0x0806), length 42: Request who-has 192.168.10.1 tell 192.168.10.10, length 28
12:00:01.000210 bc:24:11:00:00:91 > bc:24:11:0a:10:10, ethertype ARP (0x0806), length 42: Reply 192.168.10.1 is-at bc:24:11:00:00:91, length 28
12:00:01.000400 bc:24:11:0a:10:10 > bc:24:11:00:00:91, ethertype IPv4 (0x0800), length 98: 192.168.10.10 > 192.168.20.10: ICMP echo request, id 3, seq 1, length 64
12:00:02.010000 bc:24:11:0a:10:10 > bc:24:11:00:00:91, ethertype IPv4 (0x0800), length 98: 192.168.10.10 > 192.168.20.10: ICMP echo request, id 3, seq 2, length 64
...

$ sysctl net.ipv4.ip_forward
net.ipv4.ip_forward = 0
```

今度は「送信すらされない」ではなく、送信はされたが返事がない、に変わりました。

### 何が起きているか

- **A が ARP で問い合わせているのは、B（192.168.20.10）ではなくゲートウェイ（192.168.10.1）の MAC アドレス**です。宛先が別のネットワークのとき、ホストは「パケットをゲートウェイに渡す」と判断し、ゲートウェイの MAC アドレスを調べます。
- その結果、ICMP のパケットは **宛先 MAC はルーター（bc:24:11:00:00:91）、宛先 IP は B（192.168.20.10）** になっています。L2（MAC）は「次に渡す相手」、L3（IP）は「最終的な宛先」を表している、というのがこの1行で見えます。
- ARP の Request は宛先 MAC が `ff:ff:ff:ff:ff:ff`（ブロードキャスト）で、セグメント内の全員に届きます。Reply はユニキャストで A にだけ返ります。
- パケットはルーターの ens19 までは届いていますが、`net.ipv4.ip_forward = 0` なので、**Linux は自分宛てでないパケットを転送せずに捨てます**。ホストとしての OS は、勝手に別のネットワークへパケットを中継してはいけないので、既定は無効です（RFC 1122）。Windows Server も既定では転送しません。Cisco のルーターは最初から転送が有効、L3 スイッチは `ip routing` で有効にします。

## Step 3：ルーターで転送を有効にする → B まで届くが、返事が来ない

### やること

```bash
[router] sudo sysctl -w net.ipv4.ip_forward=1   # パケット転送を有効にする（再起動で元に戻る）
[router] sudo tcpdump -ni ens20 icmp            # B 側の NIC を流れる ICMP を表示
```

```bash
[B] sudo tcpdump -ni ens18 icmp   # B に届いた ICMP を表示
```

> B はインターネットにつながっていないので apt が使えません。`tcpdump: command not found` と表示された場合は、B のキャプチャは飛ばして、後の `ip route get` だけで確かめてください。

```bash
[A] ping -c 3 192.168.20.10
```

ping が終わったら両方のキャプチャを Ctrl+C で止め、B でもう1つ確認します。

```bash
[B] ip route get 192.168.10.10   # A 宛てのパケットをどの経路で送るか調べる
```

### 期待される結果

```
[A]
3 packets transmitted, 0 received, 100% packet loss, time 2042ms

[router] ens20 のキャプチャ
12:05:01.000500 IP 192.168.10.10 > 192.168.20.10: ICMP echo request, id 4, seq 1, length 64
12:05:02.010500 IP 192.168.10.10 > 192.168.20.10: ICMP echo request, id 4, seq 2, length 64
12:05:03.020500 IP 192.168.10.10 > 192.168.20.10: ICMP echo request, id 4, seq 3, length 64

[B] のキャプチャ
12:05:01.000600 IP 192.168.10.10 > 192.168.20.10: ICMP echo request, id 4, seq 1, length 64
...

[B] ip route get 192.168.10.10
RTNETLINK answers: Network is unreachable
```

ping はまだ失敗しますが、**リクエストは B まで届いています**。B から echo reply が1つも出ていません。

### 何が起きているか

- ルーターが ens19 で受け取ったパケットを、ルーティングテーブルに従って ens20 から送り出すようになりました（ルーターの `ip route` を見ると、2つのセグメントがどちらも connected で載っています）。
- B は返事を返そうとしますが、宛先の 192.168.10.10 は B から見ると別のネットワークで、B にはデフォルトゲートウェイがありません。Step 1 の A と同じで、**返事は送信すらされずに捨てられています**。
- **行きと帰りの経路は別々に決まります**。ネットワークのトラブルで一番多いパターンの1つが、この「片方向だけ届く」です。静的ルートを片側にしか入れていない、ファイアウォールが戻りだけ止めている、戻りが別の経路を通っている、などで起きます。
- 切り分け方は今やったとおりです。**経路上の各地点でキャプチャして、どこまで届いているかを確かめます**。「A から出ている → ルーターの ens19 に来ている → ens20 から出ている → B に届いている → B から返事が出ていない」と順に追えば、原因は B 側にあるとわかります。

## Step 4：B にもデフォルトゲートウェイを設定する → 疎通する

### やること

```bash
[B] sudo ip route add default via 192.168.20.1   # B にもデフォルトゲートウェイを追加
[A] ping -c 3 192.168.20.10                      # B への ping（TTL に注目）
[A] ping -c 1 192.168.10.1                       # ルーターへの ping（TTL を比べる）
[A] tracepath -n 192.168.20.10                   # B までの経路をたどる（-n は名前を引かない）
```

続けて、**ルーターの両側で MAC アドレスがどう変わるか**を見ます。A で ping を出しっぱなしにしておき、ルーターで ens19 → ens20 の順に2個ずつキャプチャします。

```bash
[A] ping 192.168.20.10          # 出しっぱなしにする（最後に Ctrl+C）
[router] sudo tcpdump -eni ens19 -c 2 icmp     # A 側で 2個だけキャプチャ
[router] sudo tcpdump -eni ens20 -c 2 icmp     # B 側で 2個だけキャプチャ
```

### 期待される結果

```
[A] ping -c 3 192.168.20.10
64 bytes from 192.168.20.10: icmp_seq=1 ttl=63 time=0.689 ms
64 bytes from 192.168.20.10: icmp_seq=2 ttl=63 time=0.551 ms
64 bytes from 192.168.20.10: icmp_seq=3 ttl=63 time=0.573 ms

[A] ping -c 1 192.168.10.1
64 bytes from 192.168.10.1: icmp_seq=1 ttl=64 time=0.311 ms

[A] tracepath -n 192.168.20.10
 1?: [LOCALHOST]                      pmtu 1500
 1:  192.168.10.1                                          0.498ms
 1:  192.168.10.1                                          0.402ms
 2:  192.168.20.10                                         0.701ms reached
     Resume: pmtu 1500 hops 2 back 2
```

```
[router] ens19（A → ルーター）
bc:24:11:0a:10:10 > bc:24:11:00:00:91, ethertype IPv4 (0x0800), length 98: 192.168.10.10 > 192.168.20.10: ICMP echo request, id 5, seq 8, length 64
bc:24:11:00:00:91 > bc:24:11:0a:10:10, ethertype IPv4 (0x0800), length 98: 192.168.20.10 > 192.168.10.10: ICMP echo reply, id 5, seq 8, length 64

[router] ens20（ルーター → B）
bc:24:11:00:00:92 > bc:24:11:0b:20:10, ethertype IPv4 (0x0800), length 98: 192.168.10.10 > 192.168.20.10: ICMP echo request, id 5, seq 12, length 64
bc:24:11:0b:20:10 > bc:24:11:00:00:92, ethertype IPv4 (0x0800), length 98: 192.168.20.10 > 192.168.10.10: ICMP echo reply, id 5, seq 12, length 64
```

### 何が起きているか

- **IP アドレスは端から端まで同じ（192.168.10.10 → 192.168.20.10）なのに、MAC アドレスはルーターの前後で入れ替わっています**。ens19 側では「A → ルーターの ens19」、ens20 側では「ルーターの ens20 → B」です。ルーターは受け取ったフレームの L2 ヘッダーを捨て、出ていくインターフェースで ARP を引き直して、新しい L2 ヘッダーを付けて送り出しています。CCNA の「MAC はホップごとに変わり、IP は変わらない」の実物です。
- **TTL が 64 から 63 に減っています**。Linux はパケットを TTL=64 で送り、ルーターを1つ通るたびに1減ります。ルーター自身（192.168.10.1）への ping が ttl=64 なのは、ルーターを経由していないからです。ルーターは TTL を書き換えたので、IP ヘッダーのチェックサムも計算し直しています。
- TTL が 0 になったパケットは捨てられ、送信元に ICMP Time Exceeded が返ります。`tracepath`（Windows の `tracert`）は、TTL=1, 2, 3… と増やしながら送り、どこで Time Exceeded が返るかで経路を調べています。
- 現場で使える知識：Windows の既定の TTL は 128、Linux は 64、Cisco などのネットワーク機器は 255 です。返事の `ttl=125` を見れば「たぶん Windows で、3ホップ先」と見当がつきます。

## Step 5：A からインターネットへ出る → NAT がないと帰ってこない

### やること

A からインターネット上の IP（1.1.1.1）に ping します。ルーターの外側（ens18）でキャプチャしておきます。

```bash
[router] sudo tcpdump -ni ens18 icmp   # 外側の NIC を流れる ICMP を表示
[A] ping -c 3 1.1.1.1                  # インターネット上の IP へ ping
```

キャプチャを止めたら、ルーターで NAT（マスカレード）を設定し、もう一度試します。

```bash
[router] sudo nft add table ip nat                     # NAT 用のテーブルを作る
[router] sudo nft add chain ip nat postrouting '{ type nat hook postrouting priority 100 ; }'   # 送信直前に処理するチェーンを作る
[router] sudo nft add rule ip nat postrouting oifname "ens18" ip saddr 192.168.0.0/16 masquerade   # ens18 から出る内側の通信の送信元を書き換える
[router] sudo nft list table ip nat                    # 設定を確認
[router] sudo tcpdump -ni ens18 icmp
```

```bash
[A] ping -c 3 1.1.1.1
```

最後に、ルーターが覚えている変換の対応表を見ます（ping の直後、30秒以内に実行）。

```bash
[A] ping -c 1 1.1.1.1
[router] sudo conntrack -L -p icmp   # NAT の変換表（コネクショントラッキング）の ICMP の分を表示
```

### 期待される結果

NAT なし：

```
[A]
3 packets transmitted, 0 received, 100% packet loss, time 2038ms

[router] ens18
12:10:01.000000 IP 192.168.10.10 > 1.1.1.1: ICMP echo request, id 6, seq 1, length 64
12:10:02.010000 IP 192.168.10.10 > 1.1.1.1: ICMP echo request, id 6, seq 2, length 64
12:10:03.020000 IP 192.168.10.10 > 1.1.1.1: ICMP echo request, id 6, seq 3, length 64
```

NAT あり：

```
[router] nft list table ip nat
table ip nat {
	chain postrouting {
		type nat hook postrouting priority srcnat; policy accept;
		oifname "ens18" ip saddr 192.168.0.0/16 masquerade
	}
}

[A]
64 bytes from 1.1.1.1: icmp_seq=1 ttl=56 time=4.81 ms
...
3 packets transmitted, 3 received, 0% packet loss, time 2003ms

[router] ens18
12:12:01.000000 IP ＜ルーターのIP＞ > 1.1.1.1: ICMP echo request, id 7, seq 1, length 64
12:12:01.004800 IP 1.1.1.1 > ＜ルーターのIP＞: ICMP echo reply, id 7, seq 1, length 64

[router] conntrack -L -p icmp
icmp     1 27 src=192.168.10.10 dst=1.1.1.1 type=8 code=0 id=8 src=1.1.1.1 dst=＜ルーターのIP＞ type=0 code=0 id=8 mark=0 use=1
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

## 撤去

### VM とブリッジを削除する

Proxmox の Shell で実行します。テンプレート（VMID 9000）は次のハンズオンでも使うので残ります。

```bash
cd /root/labs/202612-linux-router-basics
bash destroy.sh   # VM 3台とブリッジ 2つを削除し、残っていないか確認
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

```bash
qm list                        # VM の一覧
ip -br link show type bridge   # ブリッジの一覧
```

```
      VMID NAME                 STATUS     MEM(MB)    BOOTDISK(GB) PID
      9000 ubuntu-2404-cloudinit stopped    1024              10.00 0

vmbr0            UP             ...
```

911〜913 が無く、ブリッジが vmbr0 だけなら完了です。

### 作業PC の後片付け

次のハンズオンで同じ IP の VM を作り直すと、「ホストの鍵が変わった」という警告で SSH が止まります。古い鍵の記録を消しておきます（PowerShell）。

```powershell
ssh-keygen -R 192.168.10.10    # known_hosts から A の記録を消す
ssh-keygen -R 192.168.20.10    # B の記録を消す
ssh-keygen -R ＜ルーターのIP＞  # ルーターの記録を消す
```

`$HOME\.ssh\config` の `lab-router` などの設定と、鍵（`lab_ed25519`）は次回も使うので残して構いません。

## 考えてみる問い

- このハンズオンで設定した `ip route add`・`sysctl -w`・`nft add` は、VM を再起動するとすべて消えます。再起動しても残すには、それぞれどこに書けばよいでしょうか（ヒント：netplan、`/etc/sysctl.d/`、`/etc/nftables.conf`）。
- NAT を設定した状態で A から B に ping すると、B から見た送信元は 192.168.10.10 と ＜ルーターのIP＞ のどちらでしょうか。理由も含めて、キャプチャで確かめてみてください。
- A のサブネットマスクを /16（192.168.10.10/16）に変えると、デフォルトゲートウェイがあっても B に届かなくなります。なぜでしょうか。A が ARP で誰の MAC アドレスを探すかを考えてみてください。
- Windows Server で NIC を2枚持たせ（業務用と管理用など）、両方にデフォルトゲートウェイを設定すると、通信が不安定になることがあります。このハンズオンで見た「行きと帰りの経路」から、何が起きているか説明できますか。

## 実施メモの書き方

実施中に気づいたこと・疑問は .txt に書いてリポジトリ直下に置き、Claude に伝えてください。期待される結果と実際の出力が違ったときは、実際の出力をそのまま貼ってもらえれば記事を直します。
