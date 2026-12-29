#!/usr/bin/env bash
# ハンズオン 202612-hinemos-manager の環境を撤去する（テンプレート 9010・vmbr30・ホスト用の鍵は残す）。
# 実行場所: Proxmox の Web 画面 → ノード → 「Shell」（root）
set -euo pipefail
cd "$(dirname "$0")"
source ./vars.sh

for id in $ALL_IDS; do
  if qm status "$id" &>/dev/null; then
    echo "VM $id: 停止・削除"
    qm stop "$id" || true
    qm destroy "$id" --purge 1 --destroy-unreferenced-disks 1
  fi
done
rm -fv "$SNIPPET_DIR/$VENDOR_SNIPPET" "$SNIPPET_DIR/$MAIL_SNIPPET" "$KEYS_FILE"
rm -fv /root/hinemos-offline.tar
# 作り直した VM は SSH の鍵（ホスト鍵）が変わるので、ホストに記録された古い鍵を消す
for ip in $MGR_IP $SRV_IP $MAIL_IP $DL_IP; do ssh-keygen -R "$ip" &>/dev/null || true; done

echo
echo "==> 確認（何も表示されなければ撤去完了）"
qm list | awk -v ids=" $ALL_IDS " 'index(ids, " "$1" ")'
grep -l "$LAB_TAG" /etc/pve/qemu-server/*.conf 2>/dev/null || true
lvs --noheadings -o lv_name 2>/dev/null | grep -E "vm-(${ALL_IDS// /|})-" || true
ls "$SNIPPET_DIR/$VENDOR_SNIPPET" "$SNIPPET_DIR/$MAIL_SNIPPET" /root/hinemos-offline.tar 2>/dev/null || true
