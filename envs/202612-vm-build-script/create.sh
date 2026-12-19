#!/usr/bin/env bash
# ハンズオン 202612-vm-build-script の環境を作る。何度実行してもよい（あるものはスキップする）。
# 実行場所: Proxmox の Web 画面 → ノード → 「Shell」（root）
set -euo pipefail
cd "$(dirname "$0")"
source ./vars.sh

# ---------- 1. 前提の確認（足りないものがあれば、何も作らずに止まる） ----------
[[ "$CI_PASSWORD" != "change-me" ]] || { echo "vars.sh の CI_PASSWORD を変更してください"; exit 1; }
[[ -f "$SSH_PUBKEY_FILE" ]]          || { echo "公開鍵 $SSH_PUBKEY_FILE がありません"; exit 1; }
qm status "$TEMPLATE_ID" &>/dev/null || { echo "テンプレート $TEMPLATE_ID がありません"; exit 1; }
# snippets が有効なストレージの名前の一覧（1行目は見出しなので飛ばす）
SNIPPET_STORES=$(pvesm status --content snippets | awk 'NR>1 {print $1}')
grep -qx "$SNIPPET_STORAGE" <<< "$SNIPPET_STORES" \
  || { echo "ストレージ $SNIPPET_STORAGE で snippets が有効になっていません"; exit 1; }

# ---------- 2. 内部ブリッジ（無ければ作る） ----------
for br in "$BR_A" "$BR_B"; do
  if ip link show "$br" &>/dev/null; then
    echo "ブリッジ $br: あり"
  else
    ip link add name "$br" type bridge
    ip link set "$br" up
    echo "ブリッジ $br: 作成"
  fi
done

# ---------- 3. ルーターの user-data（無ければ作る） ----------
# 作り直すと中身が変わり（パスワードのハッシュは毎回違う値になる）、ルーターの次の起動で
# cloud-init が初期設定をやり直してしまう。そのため、既にあればそのまま使う
if [[ -f "$SNIPPET_DIR/$ROUTER_SNIPPET" ]]; then
  echo "user-data: あり（そのまま使う）"
else
PW_HASH=$(openssl passwd -6 "$CI_PASSWORD")
PUBKEY=$(cat "$SSH_PUBKEY_FILE")
cat > "$SNIPPET_DIR/$ROUTER_SNIPPET" <<USERDATA
#cloud-config
hostname: lab-router
manage_etc_hosts: true
users:
  - name: $CI_USER
    groups: [sudo]
    shell: /bin/bash
    sudo: ALL=(ALL) NOPASSWD:ALL
    lock_passwd: false
    passwd: '$PW_HASH'
    ssh_authorized_keys:
      - $PUBKEY
package_update: true
packages:
  - qemu-guest-agent
write_files:
  - path: /etc/sysctl.d/90-lab-router.conf
    content: |
      net.ipv4.ip_forward = 1
  - path: /etc/nftables.conf
    content: |
      #!/usr/sbin/nft -f
      flush ruleset
      table ip nat {
        chain postrouting {
          type nat hook postrouting priority srcnat; policy accept;
          oifname "eth0" masquerade
        }
      }
runcmd:
  - sysctl --system
  - systemctl enable --now nftables
  - systemctl start qemu-guest-agent
USERDATA
echo "user-data: $SNIPPET_DIR/$ROUTER_SNIPPET を作成"
fi

# ---------- 4. VM（既にあればスキップ） ----------
# new_vm <VMID> <名前>：VM が無ければテンプレートからクローンして成功(0)を返す。既にあれば失敗(1)を返す
new_vm() {
  if qm status "$1" &>/dev/null; then
    echo "VM $1 ($2): あり（スキップ）"
    return 1
  fi
  echo "VM $1 ($2): 作成"
  qm clone "$TEMPLATE_ID" "$1" --name "$2" >/dev/null
  qm set "$1" --tags "$LAB_TAG" >/dev/null
}

if new_vm "$ROUTER_ID" lab-router; then
  qm set "$ROUTER_ID" --agent 1 \
    --cicustom "user=$SNIPPET_STORAGE:snippets/$ROUTER_SNIPPET" \
    --net0 virtio,bridge="$UPLINK_BRIDGE" --ipconfig0 ip=dhcp \
    --net1 virtio,bridge="$BR_A"          --ipconfig1 ip=192.168.10.1/24 \
    --net2 virtio,bridge="$BR_B"          --ipconfig2 ip=192.168.20.1/24 >/dev/null
fi

# client <VMID> <名前> <ブリッジ> <IP/マスク> <ゲートウェイ>
client() {
  if new_vm "$1" "$2"; then
    qm set "$1" --ciuser "$CI_USER" --cipassword "$CI_PASSWORD" --sshkeys "$SSH_PUBKEY_FILE" \
      --ciupgrade 0 --net0 virtio,bridge="$3" --ipconfig0 "ip=$4,gw=$5" >/dev/null
  fi
}
client "$CLIENT_A_ID" lab-client-a "$BR_A" 192.168.10.10/24 192.168.10.1
client "$CLIENT_B_ID" lab-client-b "$BR_B" 192.168.20.10/24 192.168.20.1

# ---------- 5. 起動（止まっているものだけ） ----------
for id in "$ROUTER_ID" "$CLIENT_A_ID" "$CLIENT_B_ID"; do
  if [[ "$(qm status "$id")" == *running* ]]; then
    echo "VM $id: 起動済み"
  else
    qm start "$id"
    echo "VM $id: 起動"
  fi
done

# ---------- 6. ルーターの初期設定が終わるまで待つ ----------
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
