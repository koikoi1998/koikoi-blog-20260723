#!/usr/bin/env bash
# setup-monitor-net.sh で作った監視用のブリッジを取り除き、CML の VM の2つ目の NIC を外す。
# 先に、このブリッジにつないだ VM（hinemos-mgr）を撤去しておくこと。CML の中の bridge1 は、CML の Cockpit で消す（記事の撤去の節）。
# 実行場所: Proxmox の Web 画面 → ノード → 「Shell」（root）
set -euo pipefail
cd "$(dirname "$0")"
source ./vars.sh

CONF=/etc/network/interfaces
BEGIN="# >>> lab monitor bridge $MON_BRIDGE (envs/202612-hinemos-network)"
END="# <<< lab monitor bridge $MON_BRIDGE"

if qm config "$CML_ID" 2>/dev/null | grep -q "^net1:.*bridge=$MON_BRIDGE"; then
  qm set "$CML_ID" --delete net1 >/dev/null
  echo "VM $CML_ID の net1: 外した"
fi
if grep -l "bridge=$MON_BRIDGE" /etc/pve/qemu-server/*.conf 2>/dev/null; then
  echo "上の VM がまだ $MON_BRIDGE につながっています。先に撤去してください。"
  exit 1
fi
if grep -qF "$BEGIN" "$CONF"; then
  cp -a "$CONF" "$CONF.bak-$(date +%Y%m%d-%H%M%S)"
  ifdown "$MON_BRIDGE" || true
  # 印の行から印の行までと、その直前の空行を消す
  sed -i "/^$(printf '%s' "$BEGIN" | sed 's/[][\/.^$*]/\\&/g')\$/,/^$(printf '%s' "$END" | sed 's/[][\/.^$*]/\\&/g')\$/d" "$CONF"
  sed -i -e :a -e '/^\n*$/{$d;N;ba' -e '}' "$CONF"
  ifreload -a
  echo "$MON_BRIDGE: 削除"
fi

echo "==> 確認（何も表示されなければ完了）"
ip -br link show "$MON_BRIDGE" 2>/dev/null || true
grep -n "$MON_BRIDGE" "$CONF" || true
qm config "$CML_ID" 2>/dev/null | grep "^net1:" || true
