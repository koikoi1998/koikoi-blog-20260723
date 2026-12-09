# Proxmox 共通：Ubuntu 24.04 cloud-init テンプレート

全ハンズオンの VM の元になるテンプレート。**一度作れば使い回す**ので、各ハンズオンの撤去では削除しない。

## 作る

Proxmox の Web 画面 → ノード → 「Shell」で実行する。

```bash
mkdir -p /root/labs/proxmox-template && cd /root/labs/proxmox-template
curl -fsSLO https://raw.githubusercontent.com/koikoi1998/koikoi-blog-20260723/main/envs/proxmox-template/create-template.sh
nano create-template.sh   # 先頭の変数を確認（VMID・ストレージ・ブリッジ）
bash create-template.sh
```

## 変数

| 変数 | 既定値 | 意味 |
|---|---|---|
| `TEMPLATE_ID` | 9000 | テンプレートの VMID。ほかの VM と重ならない番号にする |
| `STORAGE` | local-lvm | VM ディスクを置くストレージ（LVM-Thin） |
| `BRIDGE` | vmbr0 | 外につながるブリッジ |
| `DISK_SIZE` | 10G | ディスクサイズ |

## 作り直す・消すとき

```bash
qm destroy 9000
rm /var/lib/vz/template/iso/noble-server-cloudimg-amd64.img
```

このテンプレートからリンククローンした VM が残っていると削除できない。先に各ハンズオンの撤去を済ませる。
