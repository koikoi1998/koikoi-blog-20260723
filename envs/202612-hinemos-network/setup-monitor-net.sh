#!/usr/bin/env bash
# 監視用のネットワーク（ブリッジ vmbr31）を Proxmox ホストに作り、CML の VM に2つ目の NIC としてつなぐ。
# ホストにはアドレスを付けない（ネットワーク機器とマネージャーの監視用 NIC だけがつながる、閉じたネットワーク）。
# Hinemos シリーズの後の回でも使うので、撤去の対象にしない。元に戻すときは remove-monitor-net.sh。
# 実行場所: Proxmox の Web 画面 → ノード → 「Shell」（root）。何度実行してもよい
set -euo pipefail
cd "$(dirname "$0")"
source ./vars.sh

CONF=/etc/network/interfaces
BEGIN="# >>> lab monitor bridge $MON_BRIDGE (envs/202612-hinemos-network)"
END="# <<< lab monitor bridge $MON_BRIDGE"

# ---------- 1. ブリッジ ----------
if grep -qF "$BEGIN" "$CONF"; then
  echo "$MON_BRIDGE: 作成済み（スキップ）"
else
  # 同じ名前のブリッジが別の用途ですでにある場合は、止める（既存の設定に混ざらないように）
  if grep -qE "^(auto|iface)[[:space:]]+$MON_BRIDGE([[:space:]]|$)" "$CONF" || ip link show "$MON_BRIDGE" &>/dev/null; then
    echo "エラー: $MON_BRIDGE はすでにあります（別の用途で作られたもの）。vars.sh の MON_BRIDGE を変えてください。"
    ip -br addr show type bridge
    exit 1
  fi
  # 監視用のネットワークが、ホストにすでにあるネットワークと重なる場合は、止める
  if ip -4 route show | awk '{print $1}' | grep -qx "$MON_NET" || ip -4 -o addr show | grep -qF " ${MON_NET%.*}."; then
    echo "エラー: $MON_NET はホストですでに使われています。vars.sh の MON_NET を変えてください。"
    ip -4 -br addr show
    exit 1
  fi
  BACKUP="$CONF.bak-$(date +%Y%m%d-%H%M%S)"
  cp -a "$CONF" "$BACKUP"
  echo "バックアップ: $BACKUP"
  cat >> "$CONF" <<CONFIG

$BEGIN
auto $MON_BRIDGE
iface $MON_BRIDGE inet manual
	bridge-ports none
	bridge-stp off
	bridge-fd 0
$END
CONFIG
  ifreload -a
  echo "$MON_BRIDGE: 作成"
fi

# ---------- 2. CML の VM の2つ目の NIC ----------
qm status "$CML_ID" &>/dev/null || { echo "CML の VM $CML_ID がありません（envs/cml）"; exit 1; }
if qm config "$CML_ID" | grep -q "^net1:.*bridge=$MON_BRIDGE"; then
  echo "VM $CML_ID の net1: $MON_BRIDGE につながっている（スキップ）"
elif qm config "$CML_ID" | grep -q "^net1:"; then
  echo "エラー: VM $CML_ID の net1 は別のブリッジにつながっています。"; qm config "$CML_ID" | grep "^net"; exit 1
else
  qm set "$CML_ID" --net1 "virtio,bridge=$MON_BRIDGE" >/dev/null
  echo "VM $CML_ID の net1: $MON_BRIDGE につないだ"
fi

echo "==> 確認"
ip -br link show "$MON_BRIDGE"
qm config "$CML_ID" | grep "^net"
