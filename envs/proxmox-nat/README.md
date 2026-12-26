# Proxmox 共通：NAT 用の内部ブリッジ（vmbr30）

固定IPを振りたい VM のための内部ネットワーク。ホームルーターの DHCP と重ならない。
**一度作れば使い回す**ので、各ハンズオンの撤去では削除しない。

| 項目 | 既定値 |
|---|---|
| ブリッジ | `vmbr30`（物理 NIC にはつながない） |
| ネットワーク | `172.30.0.0/24`（ホスト側が `172.30.0.1`） |
| 外への出口 | ホストの NAT（`vmbr0` へ MASQUERADE）。VM 側でゲートウェイ `172.30.0.1` を設定したときだけ外に出られる |

## 作る

```bash
mkdir -p /root/labs/proxmox-nat && cd /root/labs/proxmox-nat
curl -fsSLO https://raw.githubusercontent.com/koikoi1998/koikoi-blog-20260723/main/envs/proxmox-nat/setup-nat-bridge.sh
curl -fsSLO https://raw.githubusercontent.com/koikoi1998/koikoi-blog-20260723/main/envs/proxmox-nat/remove-nat-bridge.sh
# 先頭の変数を確認する（自宅の LAN と重ならないネットワークにする）
nano setup-nat-bridge.sh
bash setup-nat-bridge.sh
```

`/etc/network/interfaces` に印の行（`# >>> lab NAT bridge vmbr30`）で囲んだ設定を追記する。実行前のファイルは `/etc/network/interfaces.bak-日時` に残る。

## 元に戻す

このブリッジにつないだ VM をすべて撤去してから実行する。

```bash
bash remove-nat-bridge.sh
```

うまく戻らないときは、バックアップを戻して `ifreload -a` する。
