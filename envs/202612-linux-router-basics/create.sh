#!/usr/bin/env bash
# ハンズオン 202612-linux-router-basics の環境を作る。
# 実行場所: Proxmox の Web 画面 → ノード → 「Shell」（root）
set -euo pipefail
cd "$(dirname "$0")"
source ./vars.sh

[[ "$CI_PASSWORD" == "change-me" ]] && { echo "vars.sh の CI_PASSWORD を変更してください"; exit 1; }
[[ -f "$SSH_PUBKEY_FILE" ]] || { echo "公開鍵 $SSH_PUBKEY_FILE がありません"; exit 1; }
qm status "$TEMPLATE_ID" &>/dev/null || { echo "テンプレート $TEMPLATE_ID がありません。先に proxmox-template を作ってください"; exit 1; }

echo "==> 内部ブリッジを作成（/etc/network/interfaces は変更しない。ホスト再起動で消える）"
for br in "$BR_A" "$BR_B"; do
  if ! ip link show "$br" &>/dev/null; then
    ip link add name "$br" type bridge
    ip link set "$br" up
  fi
done

clone() { # clone <VMID> <名前>
  qm clone "$TEMPLATE_ID" "$1" --name "$2"
  qm set "$1" --tags "$LAB_TAG" \
    --ciuser "$CI_USER" --cipassword "$CI_PASSWORD" --sshkeys "$SSH_PUBKEY_FILE"
}

echo "==> ルーター VM（NIC 3枚: 外 / セグメントA / セグメントB）"
clone "$ROUTER_ID" lab-router
qm set "$ROUTER_ID" \
  --net0 virtio,bridge="$UPLINK_BRIDGE" --ipconfig0 ip=dhcp \
  --net1 virtio,bridge="$BR_A"          --ipconfig1 ip=192.168.10.1/24 \
  --net2 virtio,bridge="$BR_B"          --ipconfig2 ip=192.168.20.1/24

echo "==> クライアント A / B（ゲートウェイはわざと設定しない）"
clone "$CLIENT_A_ID" lab-client-a
qm set "$CLIENT_A_ID" --net0 virtio,bridge="$BR_A" --ipconfig0 ip=192.168.10.10/24
clone "$CLIENT_B_ID" lab-client-b
qm set "$CLIENT_B_ID" --net0 virtio,bridge="$BR_B" --ipconfig0 ip=192.168.20.10/24

echo "==> 起動"
for id in "$ROUTER_ID" "$CLIENT_A_ID" "$CLIENT_B_ID"; do qm start "$id"; done

echo
echo "完了。1〜2分待ってから、ルーターのコンソールでIPを確認してください:"
echo "  Web 画面 → VM $ROUTER_ID (lab-router) → Console → $CI_USER でログイン → ip -4 -br addr show ens18"
