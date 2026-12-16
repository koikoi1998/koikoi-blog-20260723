#!/usr/bin/env bash
# ハンズオン 202612-vm-build-script の環境を撤去する（テンプレートと snippets の設定は残す）。
# 実行場所: Proxmox の Web 画面 → ノード → 「Shell」（root）
set -euo pipefail
cd "$(dirname "$0")"
source ./vars.sh

for id in "$ROUTER_ID" "$CLIENT_A_ID" "$CLIENT_B_ID"; do
  if qm status "$id" &>/dev/null; then
    echo "VM $id: 停止・削除"
    qm stop "$id" || true
    qm destroy "$id" --purge 1 --destroy-unreferenced-disks 1
  fi
done

for br in "$BR_A" "$BR_B"; do
  if ip link show "$br" &>/dev/null; then
    echo "ブリッジ $br: 削除"
    ip link del "$br"
  fi
done

rm -fv "$SNIPPET_DIR/$ROUTER_SNIPPET"

echo
echo "==> 確認（何も表示されなければ撤去完了）"
qm list | awk -v a="$ROUTER_ID" -v b="$CLIENT_A_ID" -v c="$CLIENT_B_ID" '$1==a || $1==b || $1==c'
grep -l "$LAB_TAG" /etc/pve/qemu-server/*.conf 2>/dev/null || true
lvs --noheadings -o lv_name 2>/dev/null | grep -E "vm-($ROUTER_ID|$CLIENT_A_ID|$CLIENT_B_ID)-" || true
ip -br link show | grep -E "^($BR_A|$BR_B) " || true
ls "$SNIPPET_DIR/$ROUTER_SNIPPET" 2>/dev/null || true
