# 202612-linux-router-basics 環境

ハンズオン「Linuxルーターで2つのネットワークをつなぎ、パケットの流れを目で見る」用の環境コード。
記事: `/handson/202612-linux-router-basics`

## 構成

| VMID | 名前 | NIC | IP |
|---|---|---|---|
| 911 | lab-router | ens18 → vmbr0（外） / ens19 → vmbr911 / ens20 → vmbr912 | DHCP / 192.168.10.1/24 / 192.168.20.1/24 |
| 912 | lab-client-a | ens18 → vmbr911 | 192.168.10.10/24（ゲートウェイなし） |
| 913 | lab-client-b | ens18 → vmbr912 | 192.168.20.10/24（ゲートウェイなし） |

vmbr911 / vmbr912 は物理NICにつながっていない内部ブリッジ。`ip link add` で一時的に作るので、
`/etc/network/interfaces` は変更しない（ホストを再起動すると消える。再度 `create.sh` を流せば作り直される）。

## 前提

- `envs/proxmox-template` のテンプレート（VMID 9000）を作成済み
- 作業PCで作った SSH 公開鍵を、Proxmox ホストの `/root/lab_ed25519.pub` に置いてある

## 構築

```bash
mkdir -p /root/labs/202612-linux-router-basics && cd /root/labs/202612-linux-router-basics
for f in vars.sh create.sh destroy.sh; do
  curl -fsSLO https://raw.githubusercontent.com/koikoi1998/koikoi-blog-20260723/main/envs/202612-linux-router-basics/$f
done
nano vars.sh   # CI_PASSWORD を変更。そのほかの値も自宅環境と合っているか確認
bash create.sh
```

## 変数（vars.sh）

| 変数 | 既定値 | 意味 |
|---|---|---|
| `TEMPLATE_ID` | 9000 | 元にするテンプレート |
| `UPLINK_BRIDGE` | vmbr0 | ルーターの外側をつなぐブリッジ |
| `SSH_PUBKEY_FILE` | /root/lab_ed25519.pub | VM に登録する公開鍵 |
| `CI_USER` / `CI_PASSWORD` | ubuntu / change-me | VM のユーザー。パスワードはコンソールログイン用（SSH はパスワードでは入れない） |
| `ROUTER_ID` など | 911〜913 | このハンズオンで使う VMID |

## 撤去

```bash
cd /root/labs/202612-linux-router-basics
bash destroy.sh
```

## 撤去できたことの確認

`destroy.sh` の最後で自動的に確認する。「確認」の後に何も表示されなければ完了。手動で確認する場合:

```bash
qm list                      # 911〜913 が無く、9000（テンプレート）だけが残っている
ip -br link show type bridge # vmbr911 / vmbr912 が無い
```
