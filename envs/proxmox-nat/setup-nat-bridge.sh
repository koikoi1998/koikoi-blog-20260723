#!/usr/bin/env bash
# Proxmox ホストに NAT 用の内部ブリッジを作る（Hinemos シリーズ共通・一度だけ実行）。
# 内部ブリッジにつないだ VM は固定IPを持ち、ゲートウェイを設定した VM だけがホストの NAT で外に出られる。
# 実行場所: Proxmox の Web 画面 → ノード → 「Shell」（root）
set -euo pipefail

# ===== 環境に合わせて変更する値 =====
NAT_BRIDGE=vmbr1               # 作るブリッジの名前（既存のものと重ならないこと）
NAT_ADDR=172.30.0.1/24         # ホスト側のアドレス（VM のゲートウェイになる）
NAT_NET=172.30.0.0/24          # 内部のネットワーク（自宅の LAN と重ならないこと）
UPLINK=vmbr0                   # 外につながるブリッジ
# ====================================

CONF=/etc/network/interfaces
BEGIN="# >>> lab NAT bridge $NAT_BRIDGE (envs/proxmox-nat)"
END="# <<< lab NAT bridge $NAT_BRIDGE"

if grep -q "^iface $NAT_BRIDGE " "$CONF"; then
  echo "$NAT_BRIDGE はすでに $CONF にあります。何もしません。"
  exit 0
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
