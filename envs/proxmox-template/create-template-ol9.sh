#!/usr/bin/env bash
# Oracle Linux 9 の cloud-init テンプレートを作る（RHEL 系が必要なハンズオン共通・一度だけ実行）。
# Hinemos など、対応 OS が「RHEL / Oracle Linux」の製品を、対応表のとおりの OS で動かすために使う。
# 実行場所: Proxmox の Web 画面 → ノード → 「Shell」（root）
set -euo pipefail

# ===== 自宅環境に合わせて変更する値 =====
TEMPLATE_ID=9010                 # テンプレートの VMID
STORAGE=local-lvm                # VM ディスクを置くストレージ
BRIDGE=vmbr30                     # 既定でつなぐブリッジ（クローン時に変更できる）
# Oracle が公開している KVM 用のイメージと、その SHA256（https://yum.oracle.com/oracle-linux-templates.html に載っている値）
IMAGE_URL=https://yum.oracle.com/templates/OracleLinux/OL9/u8/x86_64/OL9U8_x86_64-kvm-b293.qcow2
IMAGE_SHA256=b12103391327abee8090686759c0d62dac9a7af2bf0f45fdf6b0d085a0fbb52b
# =======================================
# ディスクはイメージのまま（37GB。中は LVM で、/ が約32GB・swap が4GB）。シンプロビジョニングなので実際の使用量は数GB

IMG=/var/lib/vz/template/iso/$(basename "$IMAGE_URL")

if qm status "$TEMPLATE_ID" &>/dev/null; then
  echo "VMID $TEMPLATE_ID はすでに存在します。作り直す場合は先に qm destroy $TEMPLATE_ID を実行してください。"
  exit 1
fi

echo "==> クラウドイメージをダウンロードして、壊れていないか確かめる"
[[ -f "$IMG" ]] || curl -fL -o "$IMG" "$IMAGE_URL"
echo "$IMAGE_SHA256  $IMG" | sha256sum -c -

echo "==> VM を作成してイメージを取り込む"
qm create "$TEMPLATE_ID" \
  --name ol9-cloudinit \
  --ostype l26 \
  --cpu host --cores 1 --memory 1024 \
  --net0 virtio,bridge="$BRIDGE" \
  --scsihw virtio-scsi-pci \
  --scsi0 "$STORAGE:0,import-from=$IMG" \
  --ide2 "$STORAGE:cloudinit" \
  --boot order=scsi0 \
  --serial0 socket --vga serial0

echo "==> テンプレート化"
qm template "$TEMPLATE_ID"

echo "完了: VMID $TEMPLATE_ID (ol9-cloudinit)"
qm list | awk -v id="$TEMPLATE_ID" 'NR==1 || $1==id'
