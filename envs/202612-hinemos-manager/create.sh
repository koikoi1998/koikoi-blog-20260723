#!/usr/bin/env bash
# ハンズオン 202612-hinemos-manager の VM を作る。何度実行してもよい（あるものはスキップする）。
#   hinemos-mgr : Hinemos マネージャー。ゲートウェイ無し（インターネットに出られない）
#   lab-srv1    : 監視される側のサーバー。ゲートウェイ無し
#   lab-mail    : メールサーバー（本番の社内メールサーバーの代わり）。作るときに postfix を入れて設定する
#   lab-dl      : パッケージをそろえるダウンロード用。ゲートウェイあり（ホストの NAT で外に出る）
# 実行場所: Proxmox の Web 画面 → ノード → 「Shell」（root）
set -euo pipefail
cd "$(dirname "$0")"
source ./vars.sh

# ---------- 1. 前提の確認（足りないものがあれば、何も作らずに止まる） ----------
[[ "$CI_PASSWORD" != "change-me" ]]  || { echo "vars.sh の CI_PASSWORD を変更してください"; exit 1; }
[[ -f "$SSH_PUBKEY_FILE" ]]           || { echo "公開鍵 $SSH_PUBKEY_FILE がありません"; exit 1; }
qm status "$TEMPLATE_ID" &>/dev/null  || { echo "テンプレート $TEMPLATE_ID がありません（envs/proxmox-template）"; exit 1; }
ip link show "$NAT_BRIDGE" &>/dev/null || { echo "ブリッジ $NAT_BRIDGE がありません（envs/proxmox-nat）"; exit 1; }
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

# ---------- 3b. メールサーバー用の vendor-data（postfix を入れ、172.30.0.0/24 からのメールを受け取る） ----------
# 本番ではメールサーバーは既にある前提なので、ハンズオンの手順には含めず、ここで自動で用意する
cat > "$SNIPPET_DIR/$MAIL_SNIPPET" <<MAILCONF
#cloud-config
packages:
  - postfix
  - s-nail
runcmd:
  - postconf -e "inet_interfaces = all" "inet_protocols = ipv4" "mynetworks = 127.0.0.0/8, ${NAT_GW%.*}.0/$PREFIX" "mydestination = \\\$myhostname, localhost, $MAIL_DOMAIN"
  - systemctl enable --now postfix
  - firewall-cmd --permanent --add-service=smtp
  - firewall-cmd --reload
MAILCONF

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
  qm set "$MGR_ID" --cicustom "vendor=$SNIPPET_STORAGE:snippets/$VENDOR_SNIPPET" >/dev/null
fi
new_vm "$SRV_ID" "$SRV_NAME" "$SRV_MEM" "$SRV_CORES" "$SRV_IP" "" || true
if new_vm "$MAIL_ID" "$MAIL_NAME" "$MAIL_MEM" "$MAIL_CORES" "$MAIL_IP" "$NAT_GW"; then
  qm set "$MAIL_ID" --cicustom "vendor=$SNIPPET_STORAGE:snippets/$MAIL_SNIPPET" >/dev/null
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
for ip in "$DL_IP" "$SRV_IP" "$MAIL_IP" "$MGR_IP"; do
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
echo "メールサーバーの postfix: $($SSH "$CI_USER@$MAIL_IP" systemctl is-active postfix)"
echo "完了"
