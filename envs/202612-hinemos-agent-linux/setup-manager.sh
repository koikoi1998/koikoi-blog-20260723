#!/usr/bin/env bash
# 前回（202612-hinemos-manager）の Step 1・2 をまとめて実行し、Hinemos マネージャーを動く状態にする。
#   1. lab-dl でパッケージを集める（collect-packages.sh。今回はエージェントの rpm も入る）
#   2. ホストに持ち出し、hinemos-mgr に持ち込む
#   3. hinemos-mgr で install-manager.sh を実行する（オフラインで入れて起動し、80・514・162 を開ける）
# 実行場所: Proxmox の Web 画面 → ノード → 「Shell」（root）。create.sh の後に実行する。10〜15分かかる
set -euo pipefail
cd "$(dirname "$0")"
source ./vars.sh
SSH="ssh -i $HOST_KEY -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR"

for f in collect-packages.sh install-manager.sh; do
  [[ -f "$f" ]] || { echo "$f がありません。README の手順で取ってきてください"; exit 1; }
done

if [[ -f "$REPO_TAR" ]]; then
  echo "==> $REPO_TAR があるので、集め直さずに使う"
else
  echo "==> 1. lab-dl でパッケージを集める（5〜10分）"
  $SSH "$CI_USER@$DL_IP" 'sudo bash -s' < collect-packages.sh
  echo "==> ホストに持ち出す"
  $SSH "$CI_USER@$DL_IP" 'sudo tar -C /root -cf - hinemos-offline' > "$REPO_TAR"
fi
ls -lh "$REPO_TAR"

echo "==> 2. hinemos-mgr に持ち込む"
$SSH "$CI_USER@$MGR_IP" 'sudo tar -C /root -xf -' < "$REPO_TAR"

echo "==> 3. hinemos-mgr で Hinemos を入れて起動する（3〜5分）"
$SSH "$CI_USER@$MGR_IP" 'sudo bash -s' < install-manager.sh

printf "Web 画面が応答するのを待っています（最大3分）"
for _ in $(seq 36); do
  if curl -fs -o /dev/null "http://$MGR_IP/"; then
    echo " → OK"
    echo "完了。作業PC のブラウザで Web 画面を開き、初期パスワードを変えてください。"
    exit 0
  fi
  printf "."; sleep 5
done
echo; echo "Web 画面が応答しません。hinemos-mgr で systemctl is-active hinemos_manager hinemos_web を確認してください。"
exit 1
