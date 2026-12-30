#!/usr/bin/env bash
# ハンズオン 202612-hinemos-network の VM を作る。何度実行してもよい（あるものはスキップする）。
#   hinemos-mgr : Hinemos マネージャー。NIC が2つ（管理用 vmbr30・監視用 vmbr31）。ゲートウェイ無し（インターネットに出られない）
#   lab-dl      : パッケージをそろえるダウンロード用。ゲートウェイあり（ホストの NAT で外に出る）
# 先に setup-monitor-net.sh で、監視用のブリッジを作っておく
# 実行場所: Proxmox の Web 画面 → ノード → 「Shell」（root）
set -euo pipefail
cd "$(dirname "$0")"
source ./vars.sh

# ---------- 1. 前提の確認（足りないものがあれば、何も作らずに止まる） ----------
[[ "$CI_PASSWORD" != "change-me" ]]  || { echo "vars.sh の CI_PASSWORD を変更してください"; exit 1; }
[[ -f "$SSH_PUBKEY_FILE" ]]           || { echo "公開鍵 $SSH_PUBKEY_FILE がありません"; exit 1; }
qm status "$TEMPLATE_ID" &>/dev/null  || { echo "テンプレート $TEMPLATE_ID がありません（envs/proxmox-template）"; exit 1; }
ip link show "$NAT_BRIDGE" &>/dev/null || { echo "ブリッジ $NAT_BRIDGE がありません（envs/proxmox-nat）"; exit 1; }
ip link show "$MON_BRIDGE" &>/dev/null || { echo "ブリッジ $MON_BRIDGE がありません。先に bash setup-monitor-net.sh を実行してください"; exit 1; }
pvesm status --content snippets | awk 'NR>1 {print $1}' | grep -qx "$SNIPPET_STORAGE" \
  || { echo "ストレージ $SNIPPET_STORAGE で snippets が有効になっていません"; exit 1; }

# ---------- 2. ホスト用の鍵と、VM に登録する公開鍵 ----------
if [[ ! -f "$HOST_KEY" ]]; then
  ssh-keygen -q -t ed25519 -N "" -C "proxmox-host-lab" -f "$HOST_KEY"
  echo "ホスト用の鍵: 作成"
fi
cat "$SSH_PUBKEY_FILE" "$HOST_KEY.pub" > "$KEYS_FILE"

# ---------- 3. マネージャー用の vendor-data（SELinux を無効にして1回再起動する） ----------
# Hinemos マネージャーと Web クライアントは、SELinux が無効のサーバーにしか入れられない
cat > "$SNIPPET_DIR/$VENDOR_SNIPPET" <<'VENDOR'
#cloud-config
runcmd:
  - grubby --update-kernel ALL --args selinux=0
  - sed -i 's/^SELINUX=.*/SELINUX=disabled/' /etc/selinux/config
power_state:
  mode: reboot
  condition: true
VENDOR

# ---------- 4. VM（既にあればスキップ） ----------
# new_vm <VMID> <名前> <メモリ> <コア> <IP> <ゲートウェイ（空なら無し）>
new_vm() {
  if qm status "$1" &>/dev/null; then
    echo "VM $1 ($2): あり（スキップ）"
    return 1
  fi
  echo "VM $1 ($2): 作成"
  qm clone "$TEMPLATE_ID" "$1" --name "$2" >/dev/null
  local ipcfg="ip=$5/$PREFIX"
  [[ -n "$6" ]] && ipcfg="$ipcfg,gw=$6"
  qm set "$1" --tags "$LAB_TAG" --memory "$3" --cores "$4" \
    --ciuser "$CI_USER" --cipassword "$CI_PASSWORD" --sshkeys "$KEYS_FILE" --ciupgrade 0 \
    --net0 virtio,bridge="$NAT_BRIDGE" --ipconfig0 "$ipcfg" --nameserver "$NAMESERVER" >/dev/null
}

if new_vm "$MGR_ID" "$MGR_NAME" "$MGR_MEM" "$MGR_CORES" "$MGR_IP" ""; then
  # 2つ目の NIC（監視用）。ゲートウェイは付けない（同じネットワークの機器とだけ話す）
  qm set "$MGR_ID" --cicustom "vendor=$SNIPPET_STORAGE:snippets/$VENDOR_SNIPPET" \
    --net1 virtio,bridge="$MON_BRIDGE" --ipconfig1 "ip=$MGR_MON_IP/$PREFIX" >/dev/null
fi
new_vm "$DL_ID"  "$DL_NAME"  "$DL_MEM"  "$DL_CORES"  "$DL_IP"  "$NAT_GW" || true

# ---------- 5. 起動（止まっているものだけ） ----------
for id in $ALL_IDS; do
  if [[ "$(qm status "$id")" == *running* ]]; then
    echo "VM $id: 起動済み"
  else
    qm start "$id"
    echo "VM $id: 起動"
  fi
done

# ---------- 6. SSH で入れるようになるまで待つ（マネージャーは再起動のぶん遅い） ----------
SSH="ssh -i $HOST_KEY -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=3 -o LogLevel=ERROR"
# マネージャーは、初期設定の最後に再起動する。再起動の前にも SSH できてしまうので、SELinux が無効になるまで待つ
ready() {
  if [[ "$1" == "$MGR_IP" ]]; then
    [[ "$($SSH "$CI_USER@$1" getenforce 2>/dev/null)" == "Disabled" ]]
  else
    $SSH "$CI_USER@$1" 'test -f /var/lib/cloud/instance/boot-finished' 2>/dev/null
  fi
}
for ip in "$DL_IP" "$MGR_IP"; do
  printf "%s に SSH できるのを待っています（最大5分）" "$ip"
  for _ in $(seq 60); do
    if ready "$ip"; then
      echo " → OK"; continue 2
    fi
    printf "."; sleep 5
  done
  echo; echo "5分待っても入れません。VM のコンソールで、sudo cloud-init status --long を確認してください。"; exit 1
done
echo "マネージャーの SELinux: $($SSH "$CI_USER@$MGR_IP" getenforce)"
echo "完了。続けて bash setup-manager.sh を実行してください。"
