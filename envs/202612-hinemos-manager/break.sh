#!/usr/bin/env bash
# Step 6 用：環境に障害を3つ仕込む（中身は答えなので、実行前に読まない）。
# 実行場所: Proxmox の Web 画面 → ノード → 「Shell」（root）
set -euo pipefail
cd "$(dirname "$0")"
source ./vars.sh
SSH="ssh -i $HOST_KEY -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR"

$SSH "$CI_USER@$MGR_IP" 'sudo systemctl stop hinemos_web'
$SSH "$CI_USER@$MAIL_IP" 'sudo systemctl stop postfix'
$SSH "$CI_USER@$SRV_IP" 'sudo sysctl -q -w net.ipv4.icmp_echo_ignore_all=1'
echo "障害を仕込みました。記事の Step 6 の表を埋めてください。"
