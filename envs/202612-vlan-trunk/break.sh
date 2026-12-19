#!/usr/bin/env bash
# Step 4 用：障害を1つ仕込む。解く前に中身を読むと答えがわかってしまうので注意。
# 使い方: bash break.sh 1 | 2 | 3 | reset
set -euo pipefail
cd "$(dirname "$0")"
source ./vars.sh

reset_all() { # 正しい状態に戻す
  qm set "$ROUTER_ID"   --net1 "virtio=$ROUTER_MAC,bridge=$BR_LAN,trunks=10;20" >/dev/null
  qm set "$CLIENT_A_ID" --net1 "virtio=$CLIENT_A_MAC,bridge=$BR_LAN,tag=10" >/dev/null
  qm set "$CLIENT_B_ID" --net1 "virtio=$CLIENT_B_MAC,bridge=$BR_LAN,tag=20" >/dev/null
  qm guest exec "$ROUTER_ID" -- sysctl -w net.ipv4.ip_forward=1 >/dev/null
}

case "${1:-}" in
  1) reset_all
     qm set "$CLIENT_B_ID" --net1 "virtio=$CLIENT_B_MAC,bridge=$BR_LAN,tag=30" >/dev/null ;;
  2) reset_all
     qm set "$ROUTER_ID" --net1 "virtio=$ROUTER_MAC,bridge=$BR_LAN,trunks=10" >/dev/null ;;
  3) reset_all
     qm guest exec "$ROUTER_ID" -- sysctl -w net.ipv4.ip_forward=0 >/dev/null ;;
  reset) reset_all; echo "正しい状態に戻しました"; exit 0 ;;
  *) echo "使い方: bash break.sh 1 | 2 | 3 | reset"; exit 1 ;;
esac
echo "障害 $1 を仕込みました"
