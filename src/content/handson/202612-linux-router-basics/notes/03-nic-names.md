---
title: "補足：NIC の名前が eth0 になる理由"
description: "記事では ens18 と書いていたのに、実際は eth0（altname enp0s18）だった理由と、NIC の名前の決まり方"
kind: note
order: 3
tags: [linux, network, cloud-init, netplan]
pubDate: 2026-12-13
updatedDate: 2026-12-16
---

> 実施中に浮かんだ疑問：VM911 のコンソールで IP アドレスを確認したが、ens18 は存在していないようだった。`ip addr` の結果から、DHCP で払い出されたものは eth0 だと思う。altname で enp0s18 になっている。

## 結論

- 読み取りは正解です。DHCP の IP が付いているのは **eth0** で、記事の `ens18` が誤りでした（記事とスクリプトは eth0 / eth1 / eth2 に直しました）。
- Proxmox が cloud-init に渡すネットワーク設定に、**「この MAC アドレスの NIC を eth0 という名前にする」**という指定が入っているため、OS が付けた名前（enp0s18）から eth0 に付け替えられています。元の名前は `altname`（別名）として残ります。
- NIC の名前は、OS・仮想化基盤・設定のしかたで変わります。**手順書や設定に NIC 名を書く前に、`ip -br link` で実物を確認する**のが現場での基本です。

## NIC の名前が決まる流れ

```mermaid
flowchart TD
  K[カーネルが NIC を見つける<br>最初は eth0, eth1… と仮の名前] --> U[systemd/udev が<br>「予測可能な名前」に付け替え<br>例: enp0s18]
  U --> C{cloud-init / netplan に<br>set-name の指定がある?}
  C -- ある --> E[指定どおり eth0 に付け替え<br>enp0s18 は altname として残る]
  C -- ない --> P[enp0s18 のまま]
```

### 「予測可能な名前」（enp0s18、ens18 など）

昔の Linux は、NIC を見つけた順に eth0, eth1… と名前を付けていました。この順番は起動のたびに変わることがあり、「再起動したら eth0 と eth1 が入れ替わって、業務用の IP が管理用の NIC に付いた」という事故が起きていました。そこで、**ハードウェアの場所から名前を決める**方式に変わりました。

| 名前 | 意味 |
|---|---|
| `enp0s18` | **en**（Ethernet）・**p0**（PCI バス 0）・**s18**（スロット 18） |
| `ens18` | **en**・**s18**（ファームウェアが教えるスロット番号 18） |
| `eno1` | **en**・**o1**（マザーボードに載っている1番目の NIC） |

Proxmox の VM では、1枚目の NIC（net0）が PCI のスロット 18（0x12）に挿さるので、名前に `18` が付きます。`ens18` になるか `enp0s18` になるかは、仮想マシンのファームウェアがスロット番号を OS に教えるかどうかで変わります。記事を書くときに `ens18` を想定していたのは、Proxmox の VM でよく見る名前だったためで、確認不足でした。

### cloud-init が eth0 に付け替えている

VM の中で、cloud-init が作った netplan の設定ファイルを見ると、付け替えの指定が入っています。

```bash
# cloud-init が生成したネットワーク設定を表示
sudo cat /etc/netplan/50-cloud-init.yaml
```

```yaml
network:
  version: 2
  ethernets:
    eth0:
      match:
        macaddress: "bc:24:11:ed:86:9a"
      set-name: "eth0"
      dhcp4: true
```

`match: macaddress` で NIC を MAC アドレスで特定し、`set-name` で名前を付けています。**MAC アドレスは VM の設定（net0 の値）で決まっていて変わらない**ので、起動の順番に関係なく、同じ NIC が必ず同じ名前になります。名前を固定する方法として、昔の eth0 の問題も起きません。

Proxmox ホスト側で、cloud-init に何を渡しているかも確認できます。

```bash
# VM 911 に渡しているネットワーク設定を表示（Proxmox の Shell で実行）
qm cloudinit dump 911 network
```

```yaml
version: 1
config:
    - type: physical
      name: eth0
      mac_address: 'bc:24:11:ed:86:9a'
      subnets:
      - type: dhcp4
    - type: physical
      name: eth1
      mac_address: 'bc:24:11:5b:a5:28'
      ...
```

net0 → eth0、net1 → eth1、net2 → eth2 という対応は、ここで決まっています。

## Windows サーバーの構築でも同じ問題がある

Windows でも、NIC が複数ある VM を作ると「イーサネット」「イーサネット 2」「イーサネット 3」の番号と、仮想化基盤側の「ネットワークアダプター 1, 2, 3」の順番が一致しないことがあります。業務用と管理用の NIC を取り違えて IP を設定しないように、**MAC アドレスで対応を確かめてから名前を付け替える**のが確実です。

```powershell
# NIC の名前と MAC アドレスの一覧（仮想化基盤側の MAC と見比べる）
Get-NetAdapter | Select-Object Name, InterfaceDescription, MacAddress
# MAC アドレスで確認した NIC の名前を変える
Rename-NetAdapter -Name "イーサネット 2" -NewName "管理用"
```

Linux の `set-name` も Windows の `Rename-NetAdapter` も、「場所や順番ではなく、MAC アドレスで NIC を特定して、用途がわかる名前を付ける」という同じ考え方です。

## 読み進めて浮かんだ疑問

### PCI・PCIe とは

**PCI** は、NIC・RAID コントローラー・HBA・GPU などの拡張カードを、CPU やメモリとつなぐための規格（バス）です。今のサーバーで使われているのは後継の **PCIe（PCI Express）**です。

- PCIe は「レーン」という通り道を束ねて使います。`x4`、`x8`、`x16` はレーンの本数で、本数が多いほど速くなります。世代（Gen3、Gen4、Gen5）が1つ上がるごとに、1レーンあたりの速さはおよそ2倍になります（Gen3 で約 1GB/秒、Gen4 で約 2GB/秒）。
- 現場で効いてくる例：100GbE の NIC は、Gen3 の x8 スロットに挿すと、スロット側の速さが足りず性能が出ません。サーバーの仕様書の「PCIe Gen4 x16 スロット ×2」のような記載は、どのカードをどこに挿せるかを決めるための情報です。
- 各デバイスには `バス:デバイス.機能`（例：`00:12.0`）という住所があります。NIC の名前の `enp0s18` は「PCI バス 0・スロット（デバイス）18」という住所から付いています。VM の中では、仮想化基盤が仮想の PCI バスを用意していて、Proxmox は1枚目の NIC をスロット 18（16進数で 0x12）に置きます。

```bash
# PCI に接続されているデバイスの一覧（VM の中なら、仮想 NIC は Virtio network device と表示される）
lspci
```

Windows では、デバイスマネージャーで NIC のプロパティを開くと、「場所: PCI バス 0、デバイス 18、機能 0」のように同じ住所が表示されます。

### MAC アドレスは NIC ごとに付いているのか

はい、**NIC（正確には NIC のポート）ごとに1つ**付いています。4ポートの NIC なら MAC アドレスも4つです。MAC アドレスは 48 ビットで、前半 24 ビットはメーカーを表す番号（OUI）です。仮想 NIC の MAC アドレスは、仮想化基盤ごとに決まった OUI で始まるので、MAC アドレスを見ればどの基盤の VM かわかります。

| 仮想化基盤 | MAC アドレスの先頭 |
|---|---|
| Proxmox | `BC:24:11` |
| VMware（ESXi が自動で付けるもの） | `00:50:56` |
| Hyper-V | `00:15:5D` |
| Nutanix AHV | `50:6B:8D` |

### cloud-init が使う MAC アドレスは、どこで決まっているのか

**Proxmox が、VM に NIC を追加したときにランダムに決めています。** create.sh の `qm set ... --net1 virtio,bridge=vmbr911` のように MAC アドレスを指定せずに NIC を追加すると、Proxmox が `BC:24:11` で始まる MAC アドレスを作り、VM の設定に書き込みます。

```bash
# VM 911 の NIC の設定（Proxmox の Shell で実行）
qm config 911 | grep ^net
```

```
net0: virtio=BC:24:11:ED:86:9A,bridge=vmbr0
net1: virtio=BC:24:11:5B:A5:28,bridge=vmbr911
net2: virtio=BC:24:11:F6:3D:1B,bridge=vmbr912
```

この値が2か所で使われます。

1. **仮想 NIC の MAC アドレス**：VM が起動すると、仮想 NIC はこの MAC アドレスを持った NIC として OS に見えます。
2. **cloud-init に渡す設定**：Proxmox は、cloud-init 用のネットワーク設定を作るときに、同じ値を「この MAC の NIC を eth1 にする」と書き込みます。

同じ設定ファイルから両方が作られるので、必ず一致します。決まった MAC アドレスを使いたいときは、`--net1 virtio=BC:24:11:00:00:01,bridge=vmbr911` のように指定もできます。

### Windows の NIC の名前は、起動するたびに入れ替わるのか

**Windows の NIC の名前は、起動するたびに入れ替わることはありません。** 名前（「イーサネット 2」や、自分で付けた「管理用」）は、Windows がその NIC を最初に認識したときに、そのデバイスに結び付けて保存されます。昔の Linux の eth0 のように、起動の順番で付け直されることはありません。

注意が必要なのは次の2つの場面です。

- **最初に認識されたとき**：どの NIC が「イーサネット」で、どれが「イーサネット 2」になるかが、仮想化基盤側の「ネットワークアダプター 1, 2」の順番と一致するとは限りません。IP を設定する前に、MAC アドレスで対応を確かめます。
- **NIC が「別のデバイス」になったとき**：仮想 NIC を削除して追加し直した、NIC の種類を変えた（VMware で E1000 から VMXNET3 に変えたなど）、別の基盤に移行した（V2V・P2V）、といった場合です。Windows から見ると新しいデバイスなので、新しい名前（「イーサネット 3」など）が付き、IP の設定も引き継がれません。古い NIC の設定は見えない形で残り、同じ IP を設定しようとすると「この IP アドレスは別のアダプターに既に割り当てられています」という警告が出ることがあります。基盤の移行案件でよく出会う現象です。

## ハンズオン環境で確かめるには

lab-router で実行します。

```bash
# NIC の名前・状態・MAC アドレスの一覧
ip -br link
# eth0 の詳細（altname enp0s18 が表示される）
ip -d link show eth0
```
