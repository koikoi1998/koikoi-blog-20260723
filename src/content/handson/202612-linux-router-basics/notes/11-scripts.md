---
title: "補足：環境を作るスクリプトの中身（vars.sh・create.sh・destroy.sh）"
description: "準備3と撤去で使った3つのスクリプトが、何をどの順番で行っているか"
kind: note
order: 11
tags: [bash, proxmox, qm, script]
pubDate: 2026-12-16
---

> 実施中に浮かんだ疑問：ダウンロードした vars.sh などのスクリプトが、中でどのようなことをしているのかを知りたい。

## 結論

| ファイル | 役割 |
|---|---|
| vars.sh | **設定値だけを書いたファイル**。テンプレートの番号、VMID、ブリッジ名、パスワードなど。create.sh と destroy.sh の両方がこれを読み込む |
| create.sh | ①前提の確認 → ②内部ブリッジを2つ作る → ③テンプレートから VM を3台クローンし、cloud-init の値と NIC を設定 → ④起動 |
| destroy.sh | ①VM を停止・削除 → ②ブリッジを削除 → ③残っていないか確認 |

設定値（vars.sh）と手順（create.sh・destroy.sh）を分けているのは、**環境が変わっても手順のファイルを触らずに済む**ようにするためです。自宅と職場の検証環境でブリッジ名や VMID が違っても、直すのは vars.sh だけです。

## vars.sh：設定値

```bash
TEMPLATE_ID=9000                       # 元にするテンプレート
UPLINK_BRIDGE=vmbr0                    # 外につながるブリッジ
SSH_PUBKEY_FILE=/root/lab_ed25519.pub  # VM に登録する公開鍵
CI_USER=ubuntu
CI_PASSWORD=change-me
LAB_TAG=lab-202612-linux-router-basics # VM に付ける目印
ROUTER_ID=911                          # このハンズオンで使う VMID
...
```

`名前=値` で変数を定義しているだけで、実行しても何も起きません。create.sh の中の `source ./vars.sh` で読み込まれると、`$ROUTER_ID` のように使えるようになります。

## create.sh：作る

### 1. 準備と前提の確認

```bash
set -euo pipefail
cd "$(dirname "$0")"
source ./vars.sh
[[ "$CI_PASSWORD" == "change-me" ]] && { echo "vars.sh の CI_PASSWORD を変更してください"; exit 1; }
[[ -f "$SSH_PUBKEY_FILE" ]] || { echo "公開鍵 $SSH_PUBKEY_FILE がありません"; exit 1; }
qm status "$TEMPLATE_ID" &>/dev/null || { echo "テンプレート ... がありません"; exit 1; }
```

- `set -euo pipefail`：失敗したらすぐ止まる（[補足：準備で使ったコマンド](/handson/202612-linux-router-basics/notes/01-setup-commands)）。
- `cd "$(dirname "$0")"`：スクリプトが置いてあるフォルダに移動します。どこから実行しても、同じフォルダの vars.sh を読めるようにするためです。
- 続く3行は、**作り始める前に、足りないものがないか確かめる**部分です。`条件 && { 処理; }` は「条件が成り立ったら処理」、`条件 || { 処理; }` は「条件が成り立たなかったら処理」という書き方です。パスワードが初期値のまま、公開鍵のファイルが無い、テンプレートが無い、のどれかなら、メッセージを出して終わります。途中まで作ってから失敗すると後片付けが面倒なので、最初に確かめておくのが定石です。

### 2. 内部ブリッジを作る

```bash
for br in "$BR_A" "$BR_B"; do
  if ! ip link show "$br" &>/dev/null; then
    ip link add name "$br" type bridge
    ip link set "$br" up
  fi
done
```

- vmbr911 と vmbr912 の2つについて、**まだ無ければ**作ります。`ip link add ... type bridge` で Linux の中に仮想のスイッチ（ブリッジ）を作り、`ip link set ... up` で有効にします。
- 「まだ無ければ」としているので、2回実行しても失敗しません。何回実行しても同じ結果になることを**冪等（べきとう）**と言い、構築スクリプトで大事な性質です。
- `ip` コマンドで作ったブリッジは、設定ファイル（`/etc/network/interfaces`）に書いていないので、ホストを再起動すると消えます。ハンズオンの間だけ使う一時的なスイッチなので、あえてそうしています。

### 3. VM をクローンして設定する

```bash
clone() { # clone <VMID> <名前>
  qm clone "$TEMPLATE_ID" "$1" --name "$2"
  qm set "$1" --tags "$LAB_TAG" \
    --ciuser "$CI_USER" --cipassword "$CI_PASSWORD" --sshkeys "$SSH_PUBKEY_FILE"
}
```

3台に共通の処理を `clone` という関数にまとめています。`$1`・`$2` は関数に渡された1番目・2番目の値です。

| コマンド | 意味 |
|---|---|
| `qm clone 9000 911 --name lab-router` | テンプレート 9000 から、VMID 911 の VM を作る。テンプレートからのクローンは、既定で**リンククローン**（ディスクはテンプレートとの差分だけを持つ）になるので、数秒で終わる |
| `--tags` | VM に目印を付ける。Web 画面の一覧に表示され、撤去時の確認にも使う |
| `--ciuser` / `--cipassword` / `--sshkeys` | cloud-init に渡すユーザー名・パスワード・公開鍵（[補足：cloud-init の仕組み](/handson/202612-linux-router-basics/notes/10-cloud-init)） |

```bash
qm set "$ROUTER_ID" \
  --net0 virtio,bridge="$UPLINK_BRIDGE" --ipconfig0 ip=dhcp \
  --net1 virtio,bridge="$BR_A"          --ipconfig1 ip=192.168.10.1/24 \
  --net2 virtio,bridge="$BR_B"          --ipconfig2 ip=192.168.20.1/24
```

| オプション | 意味 |
|---|---|
| `--net1 virtio,bridge=vmbr911` | 2枚目の仮想 NIC を追加し、vmbr911 につなぐ。`virtio` は仮想化に最適化された NIC の種類（VMware の VMXNET3 に当たる）。MAC アドレスは Proxmox が自動で決める |
| `--ipconfig1 ip=192.168.10.1/24` | 2枚目の NIC に付ける IP を cloud-init に渡す。`gw=` を書けばデフォルトゲートウェイも設定できるが、このハンズオンではわざと書いていない |

行末の `\` は「次の行に続く」という意味で、長いコマンドを読みやすく分けるためのものです。

### 4. 起動する

```bash
for id in "$ROUTER_ID" "$CLIENT_A_ID" "$CLIENT_B_ID"; do qm start "$id"; done
```

3台を順に起動します。起動すると、Proxmox が cloud-init ドライブを作って VM に挿し、VM の中で cloud-init が動きます。

## destroy.sh：消す

```bash
for id in "$ROUTER_ID" "$CLIENT_A_ID" "$CLIENT_B_ID"; do
  if qm status "$id" &>/dev/null; then
    qm stop "$id" || true
    qm destroy "$id" --purge 1 --destroy-unreferenced-disks 1
  fi
done
```

- `qm status` で VM が存在するかを確かめ、**ある場合だけ**消します。create.sh が途中で失敗して VM が1台しかない状態でも、そのまま実行できます（冪等）。
- `qm stop ... || true`：止まっている VM に stop しても失敗扱いにしないための書き方です（`set -e` で止まらないように）。
- `--purge 1`：バックアップのジョブなど、ほかの設定に残っている VM への参照も消します。
- `--destroy-unreferenced-disks 1`：VM の設定から外れて残っていたディスクも消します。消し忘れのディスクがストレージを圧迫するのを防ぎます。

続いてブリッジを `ip link del` で消し、最後に「911〜913 の VM」「タグの付いた VM の設定ファイル」「VM のディスク（`lvs`）」「ブリッジ」が残っていないかを表示します。**何も表示されなければ、全部消えている**という確認です。

## 職場で使うときに直す場所

| 環境の違い | 直す場所 |
|---|---|
| テンプレートの VMID、ブリッジ名、VMID の範囲 | vars.sh |
| ストレージ名 | create-template.sh の `STORAGE`（クローンはテンプレートと同じストレージに作られる） |
| IP アドレスのセグメント | create.sh の `--ipconfig`（何度も変えるなら vars.sh に変数として出す） |

ESXi や Hyper-V では `qm` コマンドは使えませんが、「設定値を分ける」「作る前に確認する」「何回実行しても同じ結果にする」「消した後に残っていないか確認する」という作り方は、PowerShell や PowerCLI で書くときもそのまま使えます。
