#!/usr/bin/env bash
# Ubuntu 24.04 の cloud-init テンプレートを作る（全ハンズオン共通・一度だけ実行）。
# 実行場所: Proxmox の Web 画面 → ノード → 「Shell」（root）
set -euo pipefail

# ===== 自宅環境に合わせて変更する値 =====
TEMPLATE_ID=9000                 # テンプレートの VMID
STORAGE=local-lvm                # VM ディスクを置くストレージ
BRIDGE=vmbr0                     # 外につながるブリッジ
DISK_SIZE=10G                    # ディスクサイズ（クローン時に引き継がれる）
# =======================================

IMG_URL=https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img
IMG=/var/lib/vz/template/iso/noble-server-cloudimg-amd64.img

if qm status "$TEMPLATE_ID" &>/dev/null; then
  echo "VMID $TEMPLATE_ID はすでに存在します。作り直す場合は先に qm destroy $TEMPLATE_ID を実行してください。"
  exit 1
fi

echo "==> クラウドイメージをダウンロード"
curl -fL -o "$IMG" "$IMG_URL"

echo "==> VM を作成してイメージを取り込む"
qm create "$TEMPLATE_ID" \
  --name ubuntu-2404-cloudinit \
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

echo "完了: VMID $TEMPLATE_ID (ubuntu-2404-cloudinit)"
qm list | awk -v id="$TEMPLATE_ID" 'NR==1 || $1==id'
