#!/usr/bin/env bash
# ハンズオン 202612-hinemos-network の Step 5 で、マネージャー側に障害を仕込む（中身は答えなので、先に読まない）。
# 機器側の障害は、CML のラボ nw-trouble.yaml に入っている。
# 実行場所: Proxmox の Web 画面 → ノード → 「Shell」（root）
set -euo pipefail
cd "$(dirname "$0")"
source ./vars.sh
SSH="ssh -i $HOST_KEY -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR"

# SNMP トラップの受け口を閉じる
$SSH "$CI_USER@$MGR_IP" 'sudo firewall-cmd -q --permanent --remove-port=162/udp; sudo firewall-cmd -q --reload'

echo "障害を仕込みました。記事の Step 5 の表を埋めてください。"
