#!/usr/bin/env bash
# ハンズオン 202612-vlan-trunk の環境を撤去する（テンプレートと snippets の設定は残す）。
# 実行場所: Proxmox の Web 画面 → ノード → 「Shell」（root）
set -euo pipefail
cd "$(dirname "$0")"
source ./vars.sh

remove_vm() { # remove_vm <VMID> <名前>：名前が違う VM は、別の用途のものとみなして消さない
  qm status "$1" &>/dev/null || return 0
  local name
  name=$(qm config "$1" | awk '$1=="name:" {print $2}')
  if [[ "$name" != "$2" ]]; then
    echo "VM $1 の名前が $2 ではなく $name なので、削除しません"
    return 0
  fi
  echo "VM $1 ($2): 停止・削除"
  qm stop "$1" || true
  qm destroy "$1" --purge 1 --destroy-unreferenced-disks 1
}
remove_vm "$ROUTER_ID" lab-router
remove_vm "$CLIENT_A_ID" lab-client-a
remove_vm "$CLIENT_B_ID" lab-client-b

for br in "$BR_LAN" "$BR_MGMT"; do
  if ip link show "$br" &>/dev/null; then
    echo "ブリッジ $br: 削除"
    ip link del "$br"
  fi
done
rm -fv "$SNIPPET_DIR/$NET_SNIPPET" "$SNIPPET_DIR/$VENDOR_SNIPPET"

echo
echo "==> 確認（何も表示されなければ撤去完了）"
qm list | awk -v a="$ROUTER_ID" -v b="$CLIENT_A_ID" -v c="$CLIENT_B_ID" '$1==a || $1==b || $1==c'
lvs --noheadings -o lv_name 2>/dev/null | grep -E "vm-($ROUTER_ID|$CLIENT_A_ID|$CLIENT_B_ID)-" || true
ip -br link show | grep -E "^($BR_LAN|$BR_MGMT) " || true
ls "$SNIPPET_DIR" | grep "$LAB_TAG" || true
