---
title: "VM の作成をスクリプトにする：前回のルーター環境を、1コマンドで・再起動しても消えない形で作る"
description: "前回手で組んだルーターとクライアント2台を、qm コマンドを1つずつ打って作り、それを自分でスクリプトにまとめる。ルーターの転送と NAT は cloud-init の user-data で設定し、再起動しても消えないようにする"
kind: handson
series: network
status: done
env: [proxmox]
tags: [proxmox, qm, cloud-init, bash, script, network]
pubDate: 2026-12-16
updatedDate: 2026-12-19
---

[前回のハンズオン](/handson/202612-linux-router-basics)では、ダウンロードしたスクリプトで VM を作り、ルーターの転送と NAT をコマンドで手で設定しました。今回は次の2つを自分でできるようにします。

- **VM を作る手順を、自分で `qm` コマンドに分解し、スクリプトにまとめる。** ダウンロードしたものを動かすのではなく、1台ずつ手で作ってから、その手順をスクリプトにします。
- **ルーターの設定を、VM を作るときに流し込む。** 前回コマンドで入れた転送と NAT を cloud-init の user-data に書いておき、**作った瞬間から動き、再起動しても消えない**ルーターにします。

## このハンズオンのゴール

- `qm clone` / `qm set` / `qm start` で、テンプレートから VM を1台作れる。作られる設定を `qm config` と `qm cloudinit dump` で確かめられる
- Proxmox が作る cloud-init の設定（`--ciuser` など）と、自分で書く user-data（`--cicustom`）の違いを説明でき、使い分けられる
- 「設定値を分ける」「作る前に確かめる」「何度実行しても同じ結果になる」「消した後に残っていないか確かめる」を満たすスクリプトを自分で書ける
- ルーターの転送と NAT を、再起動しても残る形（`/etc/sysctl.d/`・`/etc/nftables.conf`）で設定できる

## 所要時間と費用

| 項目 | 目安 |
|---|---|
| 所要時間 | 約90分 |
| 費用 | 0円（自宅の Proxmox のみ） |

## 前提知識

- [前回のハンズオン](/handson/202612-linux-router-basics)の内容（構成・ポート転送での接続・転送と NAT）
- [補足：cloud-init の仕組み](/handson/202612-linux-router-basics/notes/10-cloud-init)と[補足：環境を作るスクリプトの中身](/handson/202612-linux-router-basics/notes/11-scripts)を読んでいること

## 構成

前回と同じ構成です。違いは、**VMID とブリッジの番号**（921〜923、vmbr921・vmbr922）と、**クライアントにも最初からゲートウェイがある**ことです。IP アドレスは前回と同じなので、Tera Term の `TERATERM_lab.ini`（ポート転送の設定）はそのまま使えます。

```mermaid
flowchart LR
  PC[作業PC<br>Tera Term] -- SSH --> R
  HR[ホームルーター] --- V0
  subgraph PVE[Proxmox]
    V0[vmbr0] --- R
    R["VM 921 lab-router<br>eth0: DHCP<br>eth1: 192.168.10.1<br>eth2: 192.168.20.1<br>転送・NAT は user-data で設定"]
    R --- VA[vmbr921<br>192.168.10.0/24]
    R --- VB[vmbr922<br>192.168.20.0/24]
    VA --- A["VM 922 lab-client-a<br>192.168.10.10<br>GW 192.168.10.1"]
    VB --- B["VM 923 lab-client-b<br>192.168.20.10<br>GW 192.168.20.1"]
  end
```

| 進め方 | 作るもの |
|---|---|
| Step 1：手で作る | ブリッジ2つと lab-client-a |
| Step 2：手で作る | ルーター用の user-data と lab-router |
| Step 3：スクリプトにする | vars.sh・create.sh・destroy.sh を書き、実行して lab-client-b を作る（あるものはスキップされる） |
| Step 4：確かめる | ルーターを再起動しても、転送と NAT が残っている |
| Step 5：作り直す | 全部消して、create.sh 1回で元どおりになる |

## コマンドブロックの読み方

- ブロックの上に、**どこで実行するか**（作業PC・Proxmox の Shell・VM 名）を書いています。
- `#` で始まる行は説明です。ブロックごとコピーして貼り付けても、そのまま実行できます。

## 環境の準備

### 準備1：前回のものが残っていることを確かめる

テンプレート（VMID 9000）と公開鍵は、前回作ったものを使います。

**Proxmox の Shell**

```bash
# テンプレート 9000 があること、921〜923 がまだ無いことを確かめる
qm list
# 公開鍵のファイルがあることを確かめる
cat /root/lab_ed25519.pub
```

```
      VMID NAME                 STATUS     MEM(MB)    BOOTDISK(GB) PID
      9000 ubuntu-2404-cloudinit stopped    1024              10.00 0
ssh-ed25519 AAAA... lab
```

### 準備2：snippets を置けるようにする

自分で書いた user-data のファイルを Proxmox に渡すには、そのファイルを置くストレージで「スニペット（snippets）」を有効にしておく必要があります。ストレージ `local` で有効にします。**ホストの設定を変えるので、今の値を先に記録します。**

**Proxmox の Shell**

```bash
# local ストレージの今の設定を表示（content の行を記録しておく）
grep -A4 "^dir: local" /etc/pve/storage.cfg
```

```
dir: local
	path /var/lib/vz
	content iso,vztmpl,backup
```

`content` の行（ここでは `iso,vztmpl,backup`）を**メモに控えておきます**。元に戻すときに使います。表示された値の後ろに `snippets` を足して設定します。

```bash
# 控えた値の後ろに snippets を足して設定する（控えた値が違う場合は、その値に置き換える）
pvesm set local --content iso,vztmpl,backup,snippets
# snippets が有効なストレージの一覧に local が出ることを確かめる
pvesm status --content snippets
```

```
Name         Type     Status           Total            Used       Available        %
local         dir     active        ...
```

Web 画面の「データセンター → ストレージ → local」の「内容」にも「スニペット」が加わります。ファイルを置く場所は `/var/lib/vz/snippets/` です。

> `pvesm set --content` は**追加ではなく置き換え**です。`snippets` だけを指定すると、ISO やバックアップが `local` に置けなくなります。必ず元の値に足して指定します。

### 準備3：作業フォルダを作る

**Proxmox の Shell**

```bash
# このハンズオンの作業フォルダを作って移動する
mkdir -p /root/labs/202612-vm-build-script && cd /root/labs/202612-vm-build-script
```

## Step 1：テンプレートから VM を1台、手で作る

### やること

前回 create.sh が行っていたことを、1行ずつ自分で実行します。まず lab-client-a を作ります。

**Proxmox の Shell**

```bash
# セグメント A・B 用の内部ブリッジを作って有効にする
ip link add name vmbr921 type bridge
ip link set vmbr921 up
ip link add name vmbr922 type bridge
ip link set vmbr922 up
```

```bash
# テンプレート 9000 から、VMID 922・名前 lab-client-a の VM を作る
qm clone 9000 922 --name lab-client-a
# 撤去のときに見分けるための目印（タグ）を付ける
qm set 922 --tags lab-202612-vm-build-script
```

続けて cloud-init に渡す値を設定します。パスワードは画面に表示されない形で入力し、変数 `PW` に入れてから使います（コマンドの履歴にパスワードを残さないため）。

```bash
# パスワードを入力する（入力した文字は表示されない。入力したら Enter）
read -rsp 'パスワード: ' PW; echo
# ユーザー・パスワード・公開鍵を設定し、初回起動時のパッケージ更新はしない
qm set 922 --ciuser ubuntu --cipassword "$PW" --sshkeys /root/lab_ed25519.pub --ciupgrade 0
# NIC を vmbr921 につなぎ、IP とゲートウェイを設定する
qm set 922 --net0 virtio,bridge=vmbr921 --ipconfig0 ip=192.168.10.10/24,gw=192.168.10.1
```

作った設定を確かめます。

```bash
# VM の設定を表示する
qm config 922
# この VM に渡される user-data（Proxmox が作ったもの）を表示する
qm cloudinit dump 922 user
# この VM に渡される network-config を表示する
qm cloudinit dump 922 network
```

確かめたら起動します。

```bash
# 起動する
qm start 922
```

### 期待される結果

`qm config 922`（一部）：

```
ciupgrade: 0
ciuser: ubuntu
cipassword: **********
ide2: local-lvm:vm-922-cloudinit,media=cdrom
ipconfig0: ip=192.168.10.10/24,gw=192.168.10.1
name: lab-client-a
net0: virtio=BC:24:11:xx:xx:xx,bridge=vmbr921
scsi0: local-lvm:base-9000-disk-0/vm-922-disk-0,size=10G
sshkeys: ssh-ed25519%20AAAA...
tags: lab-202612-vm-build-script
```

`qm cloudinit dump 922 user`：

```yaml
#cloud-config
hostname: lab-client-a
manage_etc_hosts: true
fqdn: lab-client-a
user: ubuntu
password: $5$...
ssh_authorized_keys:
  - ssh-ed25519 AAAA... lab
chpasswd:
  expire: False
users:
  - default
```

`qm cloudinit dump 922 network`：

```yaml
version: 1
config:
    - type: physical
      name: eth0
      mac_address: 'bc:24:11:xx:xx:xx'
      subnets:
      - type: static
        address: '192.168.10.10'
        netmask: '255.255.255.0'
        gateway: '192.168.10.1'
    - type: nameserver
      address:
      - '＜ホームルーターのIP＞'
      - '8.8.8.8'
      search:
      - 'localdomain'
```

### 何が起きているか

- `qm clone` は、テンプレートの**ディスクの差分だけを持つ VM**（リンククローン）を作ります。`scsi0` の `base-9000-disk-0/vm-922-disk-0` は「base-9000-disk-0 を元にした vm-922-disk-0」という意味です。だから数秒で終わります。
- `--ciuser` などの値は、**VM の設定（`/etc/pve/qemu-server/922.conf`）に書かれるだけ**で、この時点では VM の中には何も起きていません。VM を起動するときに、Proxmox がこの設定から user-data・network-config を作り、cloud-init ドライブ（`ide2`）に入れて VM に渡します。`qm cloudinit dump` は、その**渡す予定の中身**を表示するコマンドです。
- `--ipconfig0` の `gw=` が、network-config の `gateway` になっています。前回はわざと付けませんでしたが、今回は最初から付けておきます。DNS サーバー（`nameserver`）は指定していませんが、**Proxmox ホストの DNS 設定が自動で使われます**。
- `--ciupgrade 0` にすると、user-data から `package_upgrade: true` の行が無くなります（cloud-init は、指定が無ければパッケージを更新しません）。この時点ではルーターがまだ無く、A はインターネットに出られないので、初回起動時のパッケージ更新をやめて起動を速くしています。
- Proxmox が作る user-data で設定できるのは、**ユーザー・パスワード・鍵・パッケージ更新の有無くらい**です。ルーターの転送や NAT のような「OS の中の設定」は書けません。そこで Step 2 では user-data を自分で書きます。

## Step 2：ルーターの設定を user-data に書いて、ルーターを作る

### やること

前回コマンドで手で入れた「転送の有効化」と「NAT」を、**ファイルとして VM の中に置く** user-data を書きます。

**Proxmox の Shell**

```bash
# パスワードを入力する（Step 1 と同じもの。入力した文字は表示されない）
read -rsp 'パスワード: ' PW; echo
# パスワードを、Linux のパスワードファイルに書く形（ハッシュ）に変換する
PW_HASH=$(openssl passwd -6 "$PW")
# 公開鍵の中身を変数に入れる
PUBKEY=$(cat /root/lab_ed25519.pub)
```

```bash
# ルーター用の user-data を snippets フォルダに書く（$PW_HASH と $PUBKEY は中身に置き換わる）
cat > /var/lib/vz/snippets/lab-202612-vm-build-script-router.yaml <<EOF
#cloud-config
hostname: lab-router
manage_etc_hosts: true
users:
  - name: ubuntu
    groups: [sudo]
    shell: /bin/bash
    sudo: ALL=(ALL) NOPASSWD:ALL
    lock_passwd: false
    passwd: '$PW_HASH'
    ssh_authorized_keys:
      - $PUBKEY
package_update: true
packages:
  - qemu-guest-agent
write_files:
  - path: /etc/sysctl.d/90-lab-router.conf
    content: |
      net.ipv4.ip_forward = 1
  - path: /etc/nftables.conf
    content: |
      #!/usr/sbin/nft -f
      flush ruleset
      table ip nat {
        chain postrouting {
          type nat hook postrouting priority srcnat; policy accept;
          oifname "eth0" masquerade
        }
      }
runcmd:
  - sysctl --system
  - systemctl enable --now nftables
  - systemctl start qemu-guest-agent
EOF
# 書いた中身を確かめる（passwd と ssh_authorized_keys に実際の値が入っていること）
cat /var/lib/vz/snippets/lab-202612-vm-build-script-router.yaml
```

ルーターの VM を作ります。

```bash
# テンプレートから lab-router を作り、目印を付ける
qm clone 9000 921 --name lab-router
qm set 921 --tags lab-202612-vm-build-script
# user-data に自分で書いたファイルを使う。ゲストエージェントを有効にする
qm set 921 --cicustom "user=local:snippets/lab-202612-vm-build-script-router.yaml" --agent 1
# NIC 3枚と、それぞれの IP を設定する
qm set 921 --net0 virtio,bridge=vmbr0 --ipconfig0 ip=dhcp --net1 virtio,bridge=vmbr921 --ipconfig1 ip=192.168.10.1/24 --net2 virtio,bridge=vmbr922 --ipconfig2 ip=192.168.20.1/24
# 起動する
qm start 921
```

2〜3分待ってから、Web 画面で **VM 921（lab-router）の「概要」**を開きます。「IPs」の欄に IP アドレスが表示されたら、初期設定が終わっています（表示されるまで数分かかります）。表示された 10 で始まる IP が **＜ルーターのIP＞** です。

Tera Term で接続します。前回と同じく、「設定の読み込み」で `TERATERM_lab.ini` を読み込んでから lab-router（＜ルーターのIP＞）に接続し、開いたまま、別の Tera Term で `127.0.0.1` の `10022` 番（lab-client-a）に接続します（手順は[前回の準備4](/handson/202612-linux-router-basics#準備4作業pc-から-tera-term-で-ssh-接続する)）。

> 前回と同じ IP に新しい VM ができているので、「known hosts リストのサーバー鍵と一致しません」という警告が出ます。自分で VM を作り直したことが原因なので、「上書きして続行」を選んで構いません。

**lab-router**

```bash
# cloud-init が最後まで終わったか
cloud-init status
# 転送が有効になっているか
sysctl net.ipv4.ip_forward
# NAT のルールが入っているか
sudo nft list ruleset
```

**lab-client-a**

```bash
# ルーターを越えてインターネットに届くか
ping -c 3 1.1.1.1
# 名前解決ができるか
getent hosts github.com
```

### 期待される結果

**lab-router**

```
status: done
net.ipv4.ip_forward = 1
table ip nat {
	chain postrouting {
		type nat hook postrouting priority srcnat; policy accept;
		oifname "eth0" masquerade
	}
}
```

**lab-client-a**

```
64 bytes from 1.1.1.1: icmp_seq=1 ttl=5x time=...
...
140.82.xx.xx    github.com
```

前回は5つの Step をかけてここまで来ましたが、今回は**ルーターを起動した時点で、A からインターネットに出られる**状態になっています。

### 何が起きているか

- `--cicustom "user=..."` を指定すると、Proxmox は user-data を作らず、**指定したファイルをそのまま VM に渡します**。そのため、Step 1 で使った `--ciuser`・`--sshkeys` などはルーターでは効きません。ユーザーと鍵も自分の user-data に書いているのはこのためです。network-config と meta-data は、`--ipconfig` から Proxmox が作ったものが引き続き使われます。
- user-data の各項目が、VM の中で次のように働いています。

| 項目 | 何をするか | 前回の手作業との対応 |
|---|---|---|
| `users` | ubuntu ユーザーを作り、パスワード（ハッシュ）と公開鍵を登録する | Proxmox が作っていた部分 |
| `packages` | qemu-guest-agent をインストールする | （新しく追加） |
| `write_files` | `/etc/sysctl.d/90-lab-router.conf` と `/etc/nftables.conf` を書く | `sysctl -w`・`nft add` を、**起動時に読まれるファイル**にしたもの |
| `runcmd` | 書いたファイルを今すぐ反映し、nftables を起動時に読み込むよう有効にする | `sysctl -w`・`nft add` の実行に当たる |

- **前回の設定が再起動で消えたのは、メモリ上の設定を変えただけだったから**です。`/etc/sysctl.d/` のファイルは起動のたびに読まれ、`nftables` サービスは起動のたびに `/etc/nftables.conf` を読み込みます。今回は最初からファイルに書いたので、再起動しても残ります（Step 4 で確かめます）。
- **qemu-guest-agent** は、VM の中で動いて Proxmox と情報をやり取りするプログラムです（VMware Tools や Hyper-V の統合サービスに当たります）。これがあると、Proxmox が VM の中の IP アドレスを知ることができ、Web 画面の「概要」に IP が表示されます。前回のようにコンソールにログインして IP を調べる必要がなくなりました。
- `openssl passwd -6` は、パスワードを **SHA-512 のハッシュ**に変換します。Linux は `/etc/shadow` にパスワードそのものではなくハッシュを保存していて、user-data にもハッシュで書きます。同じパスワードでも毎回違う値になるのは、ランダムな値（ソルト）を混ぜているからです。

## Step 3：ここまでの手順をスクリプトにする

### やること

Step 1・2 で打ったコマンドを、3つのファイルにまとめます。考え方は[補足：環境を作るスクリプトの中身](/handson/202612-linux-router-basics/notes/11-scripts)のとおりです。

- **vars.sh**：環境によって変わる値。ほかの環境で使うときは、ここだけを直す
- **create.sh**：作る。**何度実行してもよい**ように、あるものはスキップする
- **destroy.sh**：消す。消した後に、残っていないかを表示する

**Proxmox の Shell**

まず vars.sh です。

```bash
# 作業フォルダに移動する
cd /root/labs/202612-vm-build-script
# vars.sh を書く（'EOF' と引用符で囲むと、中の $ は置き換わらずにそのまま書かれる）
cat > vars.sh <<'EOF'
# ハンズオン 202612-vm-build-script の設定値（create.sh / destroy.sh が読み込む）
# ===== 環境に合わせて変更する値 =====
TEMPLATE_ID=9000                       # cloud-init テンプレートの VMID
UPLINK_BRIDGE=vmbr0                    # 外（ホームルーター）につながるブリッジ
SNIPPET_STORAGE=local                  # snippets を置くストレージ
SNIPPET_DIR=/var/lib/vz/snippets       # そのストレージの snippets フォルダ
SSH_PUBKEY_FILE=/root/lab_ed25519.pub  # VM に登録する公開鍵
CI_USER=ubuntu
CI_PASSWORD=change-me                  # コンソールログイン用。必ず変更する
# ====================================

# このハンズオン専用の値（通常は変更不要）
LAB_TAG=lab-202612-vm-build-script
ROUTER_ID=921
CLIENT_A_ID=922
CLIENT_B_ID=923
BR_A=vmbr921                           # セグメントA（192.168.10.0/24）
BR_B=vmbr922                           # セグメントB（192.168.20.0/24）
ROUTER_SNIPPET=lab-202612-vm-build-script-router.yaml
EOF
# CI_PASSWORD を Step 1 と同じパスワードに変える（Ctrl+O で保存、Ctrl+X で閉じる）
nano vars.sh
```

次に create.sh です。長いので、貼り付ける前に、下の「スクリプトの読み方」と見比べながら、Step 1・2 のどのコマンドがどこに入っているかを確かめてください。

```bash
# create.sh を書く
cat > create.sh <<'EOF'
#!/usr/bin/env bash
# ハンズオン 202612-vm-build-script の環境を作る。何度実行してもよい（あるものはスキップする）。
# 実行場所: Proxmox の Web 画面 → ノード → 「Shell」（root）
set -euo pipefail
cd "$(dirname "$0")"
source ./vars.sh

# ---------- 1. 前提の確認（足りないものがあれば、何も作らずに止まる） ----------
[[ "$CI_PASSWORD" != "change-me" ]] || { echo "vars.sh の CI_PASSWORD を変更してください"; exit 1; }
[[ -f "$SSH_PUBKEY_FILE" ]]          || { echo "公開鍵 $SSH_PUBKEY_FILE がありません"; exit 1; }
qm status "$TEMPLATE_ID" &>/dev/null || { echo "テンプレート $TEMPLATE_ID がありません"; exit 1; }
# snippets が有効なストレージの名前の一覧（1行目は見出しなので飛ばす）
SNIPPET_STORES=$(pvesm status --content snippets | awk 'NR>1 {print $1}')
grep -qx "$SNIPPET_STORAGE" <<< "$SNIPPET_STORES" \
  || { echo "ストレージ $SNIPPET_STORAGE で snippets が有効になっていません"; exit 1; }

# ---------- 2. 内部ブリッジ（無ければ作る） ----------
for br in "$BR_A" "$BR_B"; do
  if ip link show "$br" &>/dev/null; then
    echo "ブリッジ $br: あり"
  else
    ip link add name "$br" type bridge
    ip link set "$br" up
    echo "ブリッジ $br: 作成"
  fi
done

# ---------- 3. ルーターの user-data（無ければ作る） ----------
# 作り直すと中身が変わり（パスワードのハッシュは毎回違う値になる）、ルーターの次の起動で
# cloud-init が初期設定をやり直してしまう。そのため、既にあればそのまま使う
if [[ -f "$SNIPPET_DIR/$ROUTER_SNIPPET" ]]; then
  echo "user-data: あり（そのまま使う）"
else
PW_HASH=$(openssl passwd -6 "$CI_PASSWORD")
PUBKEY=$(cat "$SSH_PUBKEY_FILE")
cat > "$SNIPPET_DIR/$ROUTER_SNIPPET" <<USERDATA
#cloud-config
hostname: lab-router
manage_etc_hosts: true
users:
  - name: $CI_USER
    groups: [sudo]
    shell: /bin/bash
    sudo: ALL=(ALL) NOPASSWD:ALL
    lock_passwd: false
    passwd: '$PW_HASH'
    ssh_authorized_keys:
      - $PUBKEY
package_update: true
packages:
  - qemu-guest-agent
write_files:
  - path: /etc/sysctl.d/90-lab-router.conf
    content: |
      net.ipv4.ip_forward = 1
  - path: /etc/nftables.conf
    content: |
      #!/usr/sbin/nft -f
      flush ruleset
      table ip nat {
        chain postrouting {
          type nat hook postrouting priority srcnat; policy accept;
          oifname "eth0" masquerade
        }
      }
runcmd:
  - sysctl --system
  - systemctl enable --now nftables
  - systemctl start qemu-guest-agent
USERDATA
echo "user-data: $SNIPPET_DIR/$ROUTER_SNIPPET を作成"
fi

# ---------- 4. VM（既にあればスキップ） ----------
# new_vm <VMID> <名前>：VM が無ければテンプレートからクローンして成功(0)を返す。既にあれば失敗(1)を返す
new_vm() {
  if qm status "$1" &>/dev/null; then
    echo "VM $1 ($2): あり（スキップ）"
    return 1
  fi
  echo "VM $1 ($2): 作成"
  qm clone "$TEMPLATE_ID" "$1" --name "$2" >/dev/null
  qm set "$1" --tags "$LAB_TAG" >/dev/null
}

if new_vm "$ROUTER_ID" lab-router; then
  qm set "$ROUTER_ID" --agent 1 \
    --cicustom "user=$SNIPPET_STORAGE:snippets/$ROUTER_SNIPPET" \
    --net0 virtio,bridge="$UPLINK_BRIDGE" --ipconfig0 ip=dhcp \
    --net1 virtio,bridge="$BR_A"          --ipconfig1 ip=192.168.10.1/24 \
    --net2 virtio,bridge="$BR_B"          --ipconfig2 ip=192.168.20.1/24 >/dev/null
fi

# client <VMID> <名前> <ブリッジ> <IP/マスク> <ゲートウェイ>
client() {
  if new_vm "$1" "$2"; then
    qm set "$1" --ciuser "$CI_USER" --cipassword "$CI_PASSWORD" --sshkeys "$SSH_PUBKEY_FILE" \
      --ciupgrade 0 --net0 virtio,bridge="$3" --ipconfig0 "ip=$4,gw=$5" >/dev/null
  fi
}
client "$CLIENT_A_ID" lab-client-a "$BR_A" 192.168.10.10/24 192.168.10.1
client "$CLIENT_B_ID" lab-client-b "$BR_B" 192.168.20.10/24 192.168.20.1

# ---------- 5. 起動（止まっているものだけ） ----------
for id in "$ROUTER_ID" "$CLIENT_A_ID" "$CLIENT_B_ID"; do
  if [[ "$(qm status "$id")" == *running* ]]; then
    echo "VM $id: 起動済み"
  else
    qm start "$id"
    echo "VM $id: 起動"
  fi
done

# ---------- 6. ルーターの初期設定が終わるまで待つ ----------
echo "ルーターの初期設定が終わるのを待っています（最大5分）..."
for _ in $(seq 60); do
  if qm agent "$ROUTER_ID" ping &>/dev/null; then
    echo "完了。Web 画面の VM $ROUTER_ID (lab-router) →「概要」の「IPs」で、ルーターの IP を確認してください。"
    exit 0
  fi
  sleep 5
done
echo "5分待っても応答がありません。VM $ROUTER_ID のコンソールで、sudo cloud-init status --long を確認してください。"
exit 1
EOF
```

最後に destroy.sh です（Step 5 と撤去で使います）。

```bash
# destroy.sh を書く
cat > destroy.sh <<'EOF'
#!/usr/bin/env bash
# ハンズオン 202612-vm-build-script の環境を撤去する（テンプレートと snippets の設定は残す）。
# 実行場所: Proxmox の Web 画面 → ノード → 「Shell」（root）
set -euo pipefail
cd "$(dirname "$0")"
source ./vars.sh

for id in "$ROUTER_ID" "$CLIENT_A_ID" "$CLIENT_B_ID"; do
  if qm status "$id" &>/dev/null; then
    echo "VM $id: 停止・削除"
    qm stop "$id" || true
    qm destroy "$id" --purge 1 --destroy-unreferenced-disks 1
  fi
done

for br in "$BR_A" "$BR_B"; do
  if ip link show "$br" &>/dev/null; then
    echo "ブリッジ $br: 削除"
    ip link del "$br"
  fi
done

rm -fv "$SNIPPET_DIR/$ROUTER_SNIPPET"

echo
echo "==> 確認（何も表示されなければ撤去完了）"
qm list | awk -v a="$ROUTER_ID" -v b="$CLIENT_A_ID" -v c="$CLIENT_B_ID" '$1==a || $1==b || $1==c'
grep -l "$LAB_TAG" /etc/pve/qemu-server/*.conf 2>/dev/null || true
lvs --noheadings -o lv_name 2>/dev/null | grep -E "vm-($ROUTER_ID|$CLIENT_A_ID|$CLIENT_B_ID)-" || true
ip -br link show | grep -E "^($BR_A|$BR_B) " || true
ls "$SNIPPET_DIR/$ROUTER_SNIPPET" 2>/dev/null || true
EOF
```

書けたら、文法の誤りが無いかを確かめてから、create.sh を実行します。

```bash
# 文法だけを確かめる（何も表示されなければ OK。実行はされない）
bash -n create.sh && bash -n destroy.sh
# 実行する
bash create.sh
```

最後に、3台目の Tera Term で `127.0.0.1` の `20022` 番（lab-client-b）に接続します。

**lab-client-b**

```bash
# A に届くか（ルーターを越えて）
ping -c 3 192.168.10.10
```

### 期待される結果

```
ブリッジ vmbr921: あり
ブリッジ vmbr922: あり
user-data: あり（そのまま使う）
VM 921 (lab-router): あり（スキップ）
VM 922 (lab-client-a): あり（スキップ）
VM 923 (lab-client-b): 作成
VM 921: 起動済み
VM 922: 起動済み
VM 923: 起動
ルーターの初期設定が終わるのを待っています（最大5分）...
完了。Web 画面の VM 921 (lab-router) →「概要」の「IPs」で、ルーターの IP を確認してください。
```

Step 1・2 で手で作ったものはスキップされ、**足りない lab-client-b だけが作られました**。B からの ping は `ttl=63` で返ってきます。

### スクリプトの読み方

| 部分 | 中身 | Step 1・2 との対応 |
|---|---|---|
| 1. 前提の確認 | パスワードが初期値のまま、公開鍵が無い、テンプレートが無い、snippets が無効、のどれかなら**何も作らずに**止まる | 準備1・2 で目で確かめたこと |
| 2. 内部ブリッジ | 無ければ作る。あれば「あり」と表示するだけ | Step 1 の `ip link add` |
| 3. ルーターの user-data | 無ければ vars.sh の値から作る。あればそのまま使う（理由は Step 4）。内側の `<<USERDATA` は `'` で囲んでいないので、`$CI_USER` などが値に置き換わる | Step 2 の `cat > ... <<EOF` |
| 4. VM | `new_vm` 関数で「無ければクローンしてタグを付ける」。作ったときだけ、続けて `qm set` で設定する | Step 1・2 の `qm clone`・`qm set` |
| 5. 起動 | 止まっているものだけ `qm start` する | `qm start` |
| 6. 待つ | ゲストエージェントが応答するまで5秒おきに確かめる（＝ルーターの初期設定が終わった合図） | Web 画面で IP が出るのを待っていたこと |

- `new_vm` は、VM を作ったときは「成功」、既にあったときは「失敗」を返す関数です。`if new_vm ...; then qm set ...; fi` と書くと、**作ったときだけ設定する**という意味になります。既にある VM の設定を上書きしないので、手で設定を変えた VM を壊しません。
- クライアントの設定は `client` 関数にまとめました。A と B で違うのは「VMID・名前・ブリッジ・IP・ゲートウェイ」だけなので、それを引数で渡しています。似た処理が2回以上出てきたら関数にする、というのが読みやすいスクリプトのコツです。
- 何度実行しても同じ結果になることを**冪等（べきとう）**と言います。今回の create.sh は「あればスキップ」で冪等にしています。

## Step 4：ルーターを再起動しても、転送と NAT が残ることを確かめる

### やること

前回のルーターは、再起動するとコマンドで入れた設定がすべて消えました。今回のルーターを再起動します。

**Proxmox の Shell**

```bash
# ルーターを再起動する（OS に再起動を頼む）
qm reboot 921
```

再起動すると、Tera Term の3つの接続はすべて切れます（A・B への接続も、lab-router との SSH 接続の中を通っているためです）。1分ほど待って、Tera Term 1（lab-router）→ Tera Term 2（A）の順に接続し直します。

**lab-router**

```bash
# 起動してからの時間（再起動したことの確認）
uptime
# 転送が有効なままか
sysctl net.ipv4.ip_forward
# NAT のルールが残っているか
sudo nft list ruleset
```

**lab-client-a**

```bash
# B に届くか
ping -c 3 192.168.20.10
# インターネットに届くか
ping -c 3 1.1.1.1
```

### 期待される結果

```
 12:34:56 up 0 min,  1 user,  load average: ...
net.ipv4.ip_forward = 1
table ip nat {
	chain postrouting {
	...
		oifname "eth0" masquerade
```

A からの ping は、B にもインターネットにも届きます。

### 何が起きているか

- 再起動のたびに、`systemd-sysctl` サービスが `/etc/sysctl.d/` のファイルを読んで `ip_forward = 1` を設定し、`nftables` サービスが `/etc/nftables.conf` を読み込んで NAT のルールを入れています。
- cloud-init 自体は**2回目の起動では user-data を実行し直していません**（instance-id が同じなので、初期設定済みと判断する）。
- ただし Proxmox は、**instance-id を user-data と network-config の中身から計算しています**（中身のハッシュ値）。user-data のファイルを書き換えると instance-id が変わり、次に Proxmox から起動したとき（`qm start`・`qm reboot`）に、cloud-init は「新しい VM」と判断して初期設定をやり直します。create.sh が、user-data が既にあれば作り直さないのはこのためです（パスワードのハッシュは毎回違う値になるので、作り直すだけで中身が変わってしまいます）。設定が残っているのは、cloud-init が初回に書いたファイルを、OS が起動のたびに読んでいるからです。この区別は、設定が効かないときの切り分けで効いてきます。「cloud-init が動いていない」のか、「cloud-init は動いたが、書いたファイルが読まれていない」のかで、見る場所が違います。

## Step 5：全部消して、1コマンドで作り直す

### やること

スクリプトにした一番の価値は、**いつでも同じ環境を作り直せる**ことです。全部消してから、create.sh 1回で作り直し、かかった時間を測ります。

先に Tera Term の3つのウィンドウを閉じておきます。

**Proxmox の Shell**

```bash
# 作業フォルダに移動する
cd /root/labs/202612-vm-build-script
# 全部消す
bash destroy.sh
```

```bash
# 作り直して、かかった時間を測る
time bash create.sh
```

終わったら、Web 画面の「概要」で＜ルーターのIP＞を確かめ（DHCP なので変わっていることがあります）、Tera Term で3台に接続し直します。known hosts の警告は「上書きして続行」で構いません。

**lab-client-a**

```bash
# 手で何も設定していないのに、B とインターネットに届くか
ping -c 3 192.168.20.10
ping -c 3 1.1.1.1
```

### 期待される結果

```
VM 921: 停止・削除
VM 922: 停止・削除
VM 923: 停止・削除
ブリッジ vmbr921: 削除
ブリッジ vmbr922: 削除
removed '/var/lib/vz/snippets/lab-202612-vm-build-script-router.yaml'

==> 確認（何も表示されなければ撤去完了）
```

```
ブリッジ vmbr921: 作成
ブリッジ vmbr922: 作成
...
VM 921 (lab-router): 作成
VM 922 (lab-client-a): 作成
VM 923 (lab-client-b): 作成
...
完了。Web 画面の VM 921 (lab-router) →「概要」の「IPs」で、ルーターの IP を確認してください。

real	2m30.000s
```

`real` が、作り始めてからルーターの準備ができるまでの時間です（ルーターのパッケージのダウンロードにかかる時間で変わります）。**数分で、前回90分かけた状態から始められる**ようになりました。

### 何が起きているか

- Step 1〜3 では手作業とスクリプトが混ざっていましたが、今回は**すべてがスクリプトから作られています**。手作業が混ざっていないので、何度作り直しても同じ環境になります。これを「**再現性がある**」と言います。検証環境では、壊しても数分で戻せることが、思い切った検証をするための前提になります。
- ネットワークの VM 以外でも、作り方は同じです。前回の [補足：環境を作るスクリプトの中身](/handson/202612-linux-router-basics/notes/11-scripts)の最後にまとめた「設定値を分ける」「作る前に確かめる」「何度実行しても同じ結果にする」「消した後に残っていないか確かめる」を、今回は自分で書いたスクリプトで満たしています。

## 職場の基盤に置き換えると

今回の手順は、ほかの仮想化基盤では次のものに当たります（どれも「テンプレート＋作るときに設定を流し込む」という同じ考え方です）。

| 今回（Proxmox） | VMware vSphere | Hyper-V | Nutanix AHV |
|---|---|---|---|
| テンプレート（`qm template`） | VM テンプレート（vCenter が必要） | sysprep 済みの VHDX を元にする | イメージ・テンプレート |
| `qm clone` | `New-VM -Template`（PowerCLI） | `New-VHD -Differencing` ＋ `New-VM` | `acli vm.clone` |
| `--ciuser`・`--ipconfig`（Linux） | ゲストのカスタマイズ仕様、または cloud-init | 自分で cloud-init 用の ISO を作って渡す | ゲストのカスタマイズ（cloud-init） |
| 同じことを Windows で | sysprep ＋ ゲストのカスタマイズ仕様 | sysprep ＋ 応答ファイル（unattend.xml） | sysprep ＋ 応答ファイル |
| qemu-guest-agent | VMware Tools | 統合サービス | Nutanix Guest Tools |
| bash のスクリプト | PowerShell（PowerCLI） | PowerShell（Hyper-V モジュール） | PowerShell／REST API |

## 撤去の前に：考えてみる問い

（🔍 は環境で確かめられる問い。撤去の前に取り組む）

1. **まず何も見ずに、自分の言葉で答えをメモに書きます。**
2. **🔍 の付いた問いは、今の環境で確かめます。**
3. そのあとで調べるのは構いません。「調べる前の答え」と「調べた後の答え」を分けて残しておきます。

- 🔍 create.sh を、今の状態でもう一度実行すると何が表示されるでしょうか。予想してから実行してみてください。
- create.sh を、lab-client-b の `qm clone` が終わった直後（`qm set` の前）に Ctrl+C で止めてしまいました。もう一度 create.sh を実行すると、lab-client-b はどうなるでしょうか。「あればスキップ」という作り方の弱点と、その直し方を考えてください。
- 🔍 lab-router の中で `/etc/nftables.conf` を書き換えて NAT のルールを消し、`qm reboot 921` すると、cloud-init が元に戻してくれるでしょうか。予想してから、`sudo nano /etc/nftables.conf` で `oifname "eth0" masquerade` の行を消して確かめてみてください（確かめたら、A から 1.1.1.1 への ping で結果を見ます）。
- ルーターだけ `--cicustom` で user-data を自分で書き、クライアントは `--ciuser`・`--ipconfig` のままにしました。クライアントも `--cicustom` にした方がよい場面、逆にしない方がよい理由をそれぞれ考えてください。

## 撤去

### VM・ブリッジ・user-data を削除する

先に Tera Term の3つのウィンドウを閉じておきます。テンプレート（VMID 9000）と公開鍵は、次のハンズオンでも使うので残します。

**Proxmox の Shell**

```bash
# 作業フォルダに移動する
cd /root/labs/202612-vm-build-script
# VM 3台・ブリッジ2つ・ルーターの user-data を削除し、残っていないか確認する
bash destroy.sh
```

期待される結果：

```
VM 921: 停止・削除
VM 922: 停止・削除
VM 923: 停止・削除
ブリッジ vmbr921: 削除
ブリッジ vmbr922: 削除
removed '/var/lib/vz/snippets/lab-202612-vm-build-script-router.yaml'

==> 確認（何も表示されなければ撤去完了）
```

### 撤去できたことを確認する

**Proxmox の Shell**

```bash
# VM の一覧（9000 だけが残っている）
qm list
# ブリッジの一覧（vmbr0 だけが残っている）
ip -br link show type bridge
# snippets フォルダ（何も表示されない）
ls /var/lib/vz/snippets/
```

### snippets の設定について

snippets の有効化は、次のハンズオンでも使うので**有効のまま残して構いません**。元に戻す場合は、準備2で控えた値で設定します。

**Proxmox の Shell**

```bash
# 準備2で控えた値に戻す（例：iso,vztmpl,backup）
pvesm set local --content iso,vztmpl,backup
```

### 作業フォルダについて

`/root/labs/202612-vm-build-script` の3つのファイルは、**自分で書いた VM 作成スクリプト**です。次のハンズオンや職場の検証環境で使う元になるので、残しておきます。完成版は [envs/202612-vm-build-script](https://github.com/koikoi1998/koikoi-blog-20260723/tree/main/envs/202612-vm-build-script) にもあります。
