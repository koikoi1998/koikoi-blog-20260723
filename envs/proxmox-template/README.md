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

---

# Proxmox 共通：Oracle Linux 9 cloud-init テンプレート（VMID 9010）

RHEL 系の OS が必要なハンズオン（Hinemos シリーズなど）の元になるテンプレート。9000 と同じく、各ハンズオンの撤去では削除しない。

Oracle Linux を使うのは、Hinemos などの製品の対応 OS の表に「RHEL / Oracle Linux」と載っていて、無償で使えるため（Rocky Linux や AlmaLinux は RHEL 互換だが、対応表には載っていない）。イメージは Oracle が公開している KVM 用のもの（cloud-init 入り、SELinux は Enforcing、swap 4GB あり）。

```bash
mkdir -p /root/labs/proxmox-template && cd /root/labs/proxmox-template
curl -fsSLO https://raw.githubusercontent.com/koikoi1998/koikoi-blog-20260723/main/envs/proxmox-template/create-template-ol9.sh
# 先頭の変数を確認する（既定のブリッジは vmbr30。先に envs/proxmox-nat で作っておく）
nano create-template-ol9.sh
bash create-template-ol9.sh
```

| 変数 | 既定値 | 意味 |
|---|---|---|
| `TEMPLATE_ID` | 9010 | テンプレートの VMID |
| `STORAGE` | local-lvm | VM ディスクを置くストレージ |
| `BRIDGE` | vmbr30 | 既定でつなぐブリッジ |
| `IMAGE_URL` / `IMAGE_SHA256` | OL 9.8 の KVM イメージ | 新しい版が出たら、[Oracle Linux のイメージの一覧](https://yum.oracle.com/oracle-linux-templates.html)の URL と SHA256 に差し替える |

ダウンロードしたイメージは、一覧に載っている SHA256 と照合してから取り込む。ディスクはイメージのまま（37GB。シンプロビジョニングなので実際の使用量は数GB）。

作り直す・消すとき：

```bash
qm destroy 9010
rm /var/lib/vz/template/iso/OL9U8_x86_64-kvm-b293.qcow2
```
