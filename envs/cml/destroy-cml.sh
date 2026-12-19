#!/usr/bin/env bash
# CML の VM を完全に削除する。CML の中のラボも全部消えるので、CML をもう使わないときだけ実行する。
# 実行場所: Proxmox の Web 画面 → ノード → 「Shell」（root）
set -euo pipefail
cd "$(dirname "$0")"
source ./vars.sh

if qm status "$CML_ID" &>/dev/null; then
  NAME=$(qm config "$CML_ID" | awk '$1=="name:" {print $2}')
  if [[ "$NAME" != "$CML_NAME" ]]; then
    echo "VM $CML_ID の名前が $CML_NAME ではなく $NAME なので、削除しません"
    exit 1
  fi
  qm stop "$CML_ID" || true
  qm destroy "$CML_ID" --purge 1 --destroy-unreferenced-disks 1
fi
echo
echo "==> 確認（何も表示されなければ削除完了）"
qm list | awk -v id="$CML_ID" '$1==id'
lvs --noheadings -o lv_name 2>/dev/null | grep -E "vm-$CML_ID-" || true
