---
title: "補足：cloud-init の仕組み（VM の初回起動時に何が起きているか）"
description: "cloud-init がどこから設定を受け取り、いつ何を実行し、なぜ1回しか動かないのか。Proxmox・AWS・VMware で何が共通で何が違うか"
kind: note
order: 10
tags: [cloud-init, proxmox, linux, provisioning]
pubDate: 2026-12-16
---

> 実施中に浮かんだ疑問：「cloud-init は、起動時にホスト名・ユーザー・SSH 鍵・IP アドレスなどを外から流し込む仕組み」という説明を、なんとなくしか理解できていない。今後も使うので、裏側の仕組みまで含めて理解したい。

## 結論

- cloud-init は、**VM のイメージの中に最初から入っているプログラム**です。OS の起動のたびに動き、「この VM 用の設定」がどこかに用意されていないかを探します。
- 設定の置き場所（**データソース**）は基盤ごとに違います。Proxmox は**小さな仮想 CD-ROM**に設定ファイルを入れて VM に挿し、AWS は**VM の中から HTTP で取りに行ける専用のアドレス**に設定を置きます。cloud-init はどちらにも対応しているので、**同じイメージがどの基盤でも使えます**。
- 設定の中身は主に3つです。**meta-data**（この VM の ID やホスト名）、**user-data**（ユーザー・SSH 鍵・パスワード・実行したいコマンドなど）、**network-config**（NIC と IP の設定）。
- cloud-init は VM の ID（instance-id）を覚えていて、**初めて見る ID のときだけ**ユーザー作成や SSH 鍵の登録を行います。2回目以降の起動では、同じ処理を繰り返しません。

## 全体の流れ

```mermaid
flowchart TD
  subgraph PVE[Proxmox ホスト]
    CONF["VM の設定<br>（ciuser / sshkeys / ipconfig0 など）"] -->|VM を起動するとき| ISO["cloud-init ドライブ（ide2）<br>ラベル cidata の小さなディスク<br>meta-data / user-data / network-config"]
  end
  ISO --> L
  subgraph VM[VM の中（初回起動）]
    L["① init-local<br>データソースを探す → cidata を見つける<br>network-config から netplan の設定を作る"] --> N["② init（ネットワーク起動後）<br>ホスト名・ユーザー作成<br>SSH 鍵を authorized_keys に書く<br>SSH のホスト鍵を作る"]
    N --> C["③ config<br>パッケージの更新・各種設定"]
    C --> F["④ final<br>ユーザーが指定したコマンド（runcmd）<br>完了を記録"]
  end
```

cloud-init は4段階に分かれて動きます。最初の段階（init-local）はネットワークが動き出す**前**に動き、NIC の名前や IP の設定を先に書いておきます。だから、起動した時点で eth0 に正しい IP が付いています。

## Proxmox はどうやって設定を渡しているか

Proxmox は、VM を起動するたびに、VM の設定（Web 画面の「Cloud-Init」タブの値）から小さなディスクを作り、`ide2` の CD-ROM として VM に挿しています。VM の中から中身を見られます。

**lab-router**

```bash
# ブロックデバイスの一覧。sr0（CD-ROM）が cloud-init ドライブ
lsblk
# CD-ROM を読み取り専用でマウントして中身を見る
sudo mount -o ro /dev/sr0 /mnt
ls /mnt
# user-data の中身（Proxmox が作ったもの）
cat /mnt/user-data
# 見終わったら外す
sudo umount /mnt
```

```
meta-data  network-config  user-data  vendor-data
```

```yaml
#cloud-config
hostname: lab-router
manage_etc_hosts: true
fqdn: lab-router
user: ubuntu
password: $5$...（パスワードのハッシュ）
ssh_authorized_keys:
  - ssh-ed25519 AAAA... lab
chpasswd:
  expire: False
users:
  - default
package_upgrade: true
```

`ciuser`・`cipassword`・`sshkeys` に設定した値が、そのまま user-data になっているのがわかります。network-config には、[補足：NIC の名前が eth0 になる理由](/handson/202612-linux-router-basics/notes/03-nic-names)で見た「この MAC の NIC を eth0 にして、この IP を付ける」という設定が入っています。

### 実際のログに出ていた跡

最後の `package_upgrade: true` は、「初回起動時にパッケージを最新にする」という指定です（Proxmox の既定）。実施したときの lab-router のログには、ログイン時に `*** System restart required ***` と、`Pending kernel upgrade!`（新しいカーネルが入ったので再起動が必要）が表示されていました。これは cloud-init が初回起動時にカーネルを含むパッケージを更新した跡です。インターネットにつながっていない lab-client-a・b には、この表示が出ていませんでした（更新しようとしても取りに行けないため）。

## なぜ1回しか動かないのか：instance-id

meta-data には `instance-id` という、この VM を表す ID が入っています。cloud-init は処理を終えると、その ID を VM の中（`/var/lib/cloud/`）に記録します。次の起動で同じ ID を見つけたら、「この VM はもう初期設定済み」と判断して、ユーザー作成などを繰り返しません。

これは、テンプレートを作るときに重要になります。

- テンプレートにする VM で一度 cloud-init が動いていると、その記録が残ったままクローンされます。クローン先は ID が違うので処理は動きますが、**SSH のホスト鍵や machine-id（OS を識別する ID）が全台で同じになる**などの問題が起きることがあります。
- そのため、動かした VM からテンプレートを作るときは、`sudo cloud-init clean` で記録を消し、machine-id なども初期化してからテンプレート化します。今回のテンプレートは、一度も起動していないクラウドイメージから直接作ったので、この作業が要りませんでした。
- Windows の sysprep で「一般化（generalize）」してからイメージにするのと、同じ目的の作業です。sysprep はコンピューターごとに違うべき ID（SID など）を消して、展開先で作り直させます。

## 基盤ごとの違い

| | Proxmox | AWS EC2 | VMware vSphere |
|---|---|---|---|
| 設定の渡し方 | 仮想 CD-ROM（cidata） | VM の中から `http://169.254.169.254/` に HTTP で取りに行く | VM の詳細設定（guestinfo）や VMware Tools 経由 |
| cloud-init 側の名前 | NoCloud | Ec2 | VMware |
| user-data の書き方 | 同じ（`#cloud-config` の YAML） | 同じ | 同じ |

渡し方は違っても、**user-data の書き方は共通**です。一度覚えれば、どの基盤でも同じ書き方で VM の初期設定を自動化できます。Proxmox でも、Web 画面の項目では足りない設定（パッケージのインストールやコマンドの実行）は、自分で書いた user-data を渡せます（`--cicustom`）。これは、VM をスクリプトで作るハンズオンで扱う予定です。

## ハンズオン環境で確かめるには

**lab-router**

```bash
# cloud-init が最後まで終わったか（status: done）と、どのデータソースを使ったか
sudo cloud-init status --long
# cloud-init の詳しいログ（どの段階で何をしたか）
sudo less /var/log/cloud-init.log
# cloud-init が実行したコマンドの出力（パッケージ更新の様子など）
sudo less /var/log/cloud-init-output.log
```

**Proxmox の Shell**

```bash
# VM 911 に渡す user-data / network-config / meta-data を表示
qm cloudinit dump 911 user
qm cloudinit dump 911 network
qm cloudinit dump 911 meta
```
