#!/usr/bin/env bash
# ハンズオン 202612-vlan-trunk の環境を作る（VLAN はまだ設定しない）。
# 実行場所: Proxmox の Web 画面 → ノード → 「Shell」（root）
set -euo pipefail
cd "$(dirname "$0")"
source ./vars.sh

# ---------- 1. 前提の確認 ----------
[[ "$CI_PASSWORD" != "change-me" ]] || { echo "vars.sh の CI_PASSWORD を変更してください"; exit 1; }
[[ -f "$SSH_PUBKEY_FILE" ]]          || { echo "公開鍵 $SSH_PUBKEY_FILE がありません"; exit 1; }
qm status "$TEMPLATE_ID" &>/dev/null || { echo "テンプレート $TEMPLATE_ID がありません"; exit 1; }
SNIPPET_STORES=$(pvesm status --content snippets | awk 'NR>1 {print $1}')
grep -qx "$SNIPPET_STORAGE" <<< "$SNIPPET_STORES" \
  || { echo "ストレージ $SNIPPET_STORAGE で snippets が有効になっていません"; exit 1; }
# 同じ VMID の VM があれば、何も作らずに止まる（作りかけの VM や、別の用途の VM を触らないため）
for id in "$ROUTER_ID" "$CLIENT_A_ID" "$CLIENT_B_ID"; do
  if qm status "$id" &>/dev/null; then
    echo "VM $id が既にあります。このハンズオンの VM なら、destroy.sh で消してから実行してください"
    exit 1
  fi
done

# ---------- 2. ブリッジ（仮想スイッチ） ----------
# vlan_filtering 1 を付けると、ポートごとに VLAN を設定できるスイッチになる
ip link show "$BR_LAN"  &>/dev/null || ip link add name "$BR_LAN" type bridge vlan_filtering 1
ip link show "$BR_MGMT" &>/dev/null || ip link add name "$BR_MGMT" type bridge
ip link set "$BR_LAN" up
ip link set "$BR_MGMT" up
echo "ブリッジ $BR_LAN（VLAN 対応）と $BR_MGMT（管理用）を用意"

# ---------- 3. ルーター用の cloud-init のファイル ----------
# network-config：eth1 は「有効にするだけで IP なし」にしたいので、自分で書く
cat > "$SNIPPET_DIR/$NET_SNIPPET" <<NETWORK
version: 2
ethernets:
  eth0:
    match: {macaddress: "02:00:00:09:31:00"}
    set-name: eth0
    dhcp4: true
  eth1:
    match: {macaddress: "$ROUTER_MAC"}
    set-name: eth1
    optional: true
  eth2:
    match: {macaddress: "02:00:00:09:31:02"}
    set-name: eth2
    addresses: [192.168.99.1/24]
NETWORK
# vendor-data：ユーザーと鍵は Proxmox に任せ、足りない設定だけを足す
cat > "$SNIPPET_DIR/$VENDOR_SNIPPET" <<'VENDOR'
#cloud-config
packages:
  - qemu-guest-agent
write_files:
  - path: /etc/sysctl.d/90-lab-router.conf
    content: |
      net.ipv4.ip_forward = 1
runcmd:
  - sysctl --system
  - systemctl start qemu-guest-agent
VENDOR

# ---------- 4. VM ----------
new_vm() { # new_vm <VMID> <名前>
  echo "VM $1 ($2) を作成"
  qm clone "$TEMPLATE_ID" "$1" --name "$2" >/dev/null
  qm set "$1" --tags "$LAB_TAG" --ciupgrade 0 \
    --ciuser "$CI_USER" --cipassword "$CI_PASSWORD" --sshkeys "$SSH_PUBKEY_FILE" >/dev/null
}

# ルーターの net1 は、VLAN 10 と 20 のタグ付きフレームを通すトランクポート
new_vm "$ROUTER_ID" lab-router
qm set "$ROUTER_ID" --agent 1 \
  --cicustom "network=$SNIPPET_STORAGE:snippets/$NET_SNIPPET,vendor=$SNIPPET_STORAGE:snippets/$VENDOR_SNIPPET" \
  --net0 "virtio=02:00:00:09:31:00,bridge=$UPLINK_BRIDGE" \
  --net1 "virtio=$ROUTER_MAC,bridge=$BR_LAN,trunks=10;20" \
  --net2 "virtio=02:00:00:09:31:02,bridge=$BR_MGMT" >/dev/null

client() { # client <VMID> <名前> <業務用MAC> <管理用IP> <業務用IP> <ゲートウェイ>
  new_vm "$1" "$2"
  qm set "$1" \
    --net0 "virtio=${3%:01}:00,bridge=$BR_MGMT" --ipconfig0 "ip=$4/24" \
    --net1 "virtio=$3,bridge=$BR_LAN"           --ipconfig1 "ip=$5/24,gw=$6" >/dev/null
}
client "$CLIENT_A_ID" lab-client-a "$CLIENT_A_MAC" 192.168.99.10 192.168.10.10 192.168.10.1
client "$CLIENT_B_ID" lab-client-b "$CLIENT_B_MAC" 192.168.99.20 192.168.20.10 192.168.20.1

# ---------- 5. 起動して、ルーターの初期設定が終わるまで待つ ----------
for id in "$ROUTER_ID" "$CLIENT_A_ID" "$CLIENT_B_ID"; do qm start "$id"; done
echo "ルーターの初期設定が終わるのを待っています（最大5分）..."
for _ in $(seq 60); do
  if qm agent "$ROUTER_ID" ping &>/dev/null; then
    echo "完了。Web 画面の VM $ROUTER_ID (lab-router) →「概要」の「IPs」で、ルーターの IP を確認してください。"
    exit 0
  fi
  sleep 5
done
echo "5分待っても応答がありません。VM $ROUTER_ID のコンソールで、sudo cloud-init status --long を確認してください。"
exit 1
