#!/usr/bin/env bash
# Rocky Linux 9 の cloud-init テンプレートを作る（RHEL 系が必要なハンズオン共通・一度だけ実行）。
# 実行場所: Proxmox の Web 画面 → ノード → 「Shell」（root）
set -euo pipefail

# ===== 自宅環境に合わせて変更する値 =====
TEMPLATE_ID=9010                 # テンプレートの VMID
STORAGE=local-lvm                # VM ディスクを置くストレージ
BRIDGE=vmbr1                     # 既定でつなぐブリッジ（クローン時に変更できる）
DISK_SIZE=20G                    # ディスクサイズ（クローン時に引き継がれる）
# =======================================

BASE=https://dl.rockylinux.org/pub/rocky/9/images/x86_64
NAME=Rocky-9-GenericCloud-Base.latest.x86_64.qcow2
IMG=/var/lib/vz/template/iso/$NAME

if qm status "$TEMPLATE_ID" &>/dev/null; then
  echo "VMID $TEMPLATE_ID はすでに存在します。作り直す場合は先に qm destroy $TEMPLATE_ID を実行してください。"
  exit 1
fi

echo "==> クラウドイメージをダウンロードして、壊れていないか確かめる"
curl -fL -o "$IMG" "$BASE/$NAME"
EXPECTED=$(curl -fsSL "$BASE/$NAME.CHECKSUM" | awk -F' = ' '/^SHA256/ {print $2}')
echo "$EXPECTED  $IMG" | sha256sum -c -

echo "==> VM を作成してイメージを取り込む"
qm create "$TEMPLATE_ID" \
  --name rocky9-cloudinit \
  --ostype l26 \
  --cpu host --cores 1 --memory 1024 \
  --net0 virtio,bridge="$BRIDGE" \
  --scsihw virtio-scsi-pci \
  --scsi0 "$STORAGE:0,import-from=$IMG" \
  --ide2 "$STORAGE:cloudinit" \
  --boot order=scsi0 \
  --serial0 socket --vga serial0

qm disk resize "$TEMPLATE_ID" scsi0 "$DISK_SIZE"

echo "==> テンプレート化"
qm template "$TEMPLATE_ID"

echo "完了: VMID $TEMPLATE_ID (rocky9-cloudinit)"
qm list | awk -v id="$TEMPLATE_ID" 'NR==1 || $1==id'
