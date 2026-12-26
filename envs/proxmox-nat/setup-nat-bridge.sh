#!/usr/bin/env bash
# Proxmox ホストに NAT 用の内部ブリッジを作る（Hinemos シリーズ共通・一度だけ実行）。
# 内部ブリッジにつないだ VM は固定IPを持ち、ゲートウェイを設定した VM だけがホストの NAT で外に出られる。
# 実行場所: Proxmox の Web 画面 → ノード → 「Shell」（root）
set -euo pipefail

# ===== 環境に合わせて変更する値 =====
NAT_BRIDGE=vmbr30              # 作るブリッジの名前（既存のものと重ならないこと。ip -br link で確かめる）
NAT_ADDR=172.30.0.1/24         # ホスト側のアドレス（VM のゲートウェイになる）
NAT_NET=172.30.0.0/24          # 内部のネットワーク（自宅の LAN と重ならないこと）
UPLINK=vmbr0                   # 外につながるブリッジ
# ====================================

CONF=/etc/network/interfaces
BEGIN="# >>> lab NAT bridge $NAT_BRIDGE (envs/proxmox-nat)"
END="# <<< lab NAT bridge $NAT_BRIDGE"

# すでに作ってある（このスクリプトの印がある）なら、何もしない
if grep -qF "$BEGIN" "$CONF"; then
  echo "$NAT_BRIDGE はこのスクリプトで作成済みです。何もしません。"
  exit 0
fi
# 同じ名前のブリッジが別の用途ですでにある場合は、止める（既存の設定に混ざらないように）
if grep -qE "^(auto|iface)[[:space:]]+$NAT_BRIDGE([[:space:]]|$)" "$CONF" || ip link show "$NAT_BRIDGE" &>/dev/null; then
  echo "エラー: $NAT_BRIDGE はすでにあります（別の用途で作られたもの）。NAT_BRIDGE を、使われていない名前に変えてください。"
  echo "今あるブリッジ:"; ip -br addr show type bridge
  exit 1
fi
# 内部のネットワークが、ホストにすでにあるネットワークと重なる場合は、止める
if ip -4 route show | awk '{print $1}' | grep -qx "$NAT_NET" || ip -4 -o addr show | grep -qF " ${NAT_ADDR%/*}/"; then
  echo "エラー: $NAT_NET はホストですでに使われています。NAT_ADDR と NAT_NET を変えてください。"
  ip -4 -br addr show
  exit 1
fi

BACKUP="$CONF.bak-$(date +%Y%m%d-%H%M%S)"
cp -a "$CONF" "$BACKUP"
echo "==> バックアップ: $BACKUP"

cat >> "$CONF" <<CONFIG

$BEGIN
auto $NAT_BRIDGE
iface $NAT_BRIDGE inet static
	address $NAT_ADDR
	bridge-ports none
	bridge-stp off
	bridge-fd 0
	post-up   echo 1 > /proc/sys/net/ipv4/ip_forward
	post-up   iptables -t nat -A POSTROUTING -s '$NAT_NET' -o $UPLINK -j MASQUERADE
	post-down iptables -t nat -D POSTROUTING -s '$NAT_NET' -o $UPLINK -j MASQUERADE
$END
CONFIG

echo "==> 設定を反映"
ifreload -a

echo "==> 確認"
ip -br addr show "$NAT_BRIDGE"
iptables -t nat -S POSTROUTING | grep -- "$NAT_NET"
sysctl net.ipv4.ip_forward
