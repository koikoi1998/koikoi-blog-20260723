#!/usr/bin/env bash
# CML の VM を作る（起動はしない）。CML は今後のハンズオンでも使うので、撤去の対象にしない。
# 実行場所: Proxmox の Web 画面 → ノード → 「Shell」（root）
set -euo pipefail
cd "$(dirname "$0")"
source ./vars.sh

# ---------- 1. 前提の確認 ----------
if qm status "$CML_ID" &>/dev/null; then
  echo "VM $CML_ID が既にあります。作り直すときは、destroy-cml.sh で消してから実行してください"
  exit 1
fi
# CML は VM の中で機器（VM）を動かすので、入れ子の仮想化が必要
NESTED=$(cat /sys/module/kvm_{amd,intel}/parameters/nested 2>/dev/null || true)
[[ "$NESTED" =~ ^(1|Y)$ ]] || { echo "入れ子の仮想化（nested）が無効です: '$NESTED'"; exit 1; }

shopt -s nullglob
OVAS=("$OVA_DIR"/cml2*.ova)
ISOS=("$ISO_DIR"/refplat*.iso)
[[ ${#OVAS[@]} -eq 1 ]] || { echo "$OVA_DIR に cml2*.ova が1つだけある状態にしてください（今は ${#OVAS[@]} 個）"; exit 1; }
[[ ${#ISOS[@]} -eq 1 ]] || { echo "$ISO_DIR に refplat*.iso が1つだけある状態にしてください（今は ${#ISOS[@]} 個）"; exit 1; }

# 空き容量（pvesm status の Available は KiB 単位）。CML のディスクは 32GB
FREE_GB=$(pvesm status --storage "$DISK_STORAGE" | awk 'NR==2 {print int($6/1024/1024)}')
[[ "$FREE_GB" -ge 40 ]] || { echo "$DISK_STORAGE の空きが ${FREE_GB}GB です。40GB 以上必要です"; exit 1; }

# ---------- 2. OVA からディスクを取り出す（OVA の中身は tar） ----------
WORK=$(mktemp -d -p "$OVA_DIR")
trap 'rm -rf "$WORK"' EXIT
echo "OVA を展開しています..."
tar -xf "${OVAS[0]}" -C "$WORK"
VMDKS=("$WORK"/*.vmdk)
[[ ${#VMDKS[@]} -eq 1 ]] || { echo "OVA の中のディスク（vmdk）が1つではありません: ${VMDKS[*]}"; exit 1; }

# ---------- 3. VM ----------
# --cpu host：CPU の仮想化機能を VM に見せる / --bios ovmf：CML は UEFI で起動する
# ISO は SCSI（scsi1）に付ける。IDE（ide2）に付けると、CML の初期設定で見つからなかった
echo "VM $CML_ID ($CML_NAME) を作成"
qm create "$CML_ID" --name "$CML_NAME" --ostype l26 --cpu host --cores "$CORES" --memory "$MEMORY" --balloon 0 \
  --bios ovmf --efidisk0 "$DISK_STORAGE:0,efitype=4m,pre-enrolled-keys=0" \
  --scsihw virtio-scsi-pci --net0 "virtio,bridge=$BRIDGE" \
  --scsi1 "$ISO_STORAGE:iso/$(basename "${ISOS[0]}"),media=cdrom" >/dev/null
echo "ディスクを取り込んでいます（数分かかる）..."
qm set "$CML_ID" --scsi0 "$DISK_STORAGE:0,import-from=${VMDKS[0]}" --boot order=scsi0
echo "完了。VM $CML_ID を起動し、「コンソール」で初期設定を進めてください。"
