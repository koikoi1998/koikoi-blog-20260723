#!/usr/bin/env bash
# Step 5 用：環境に障害を3つ仕込む（中身は答えなので、実行前に読まない）。
# 実行場所: Proxmox の Web 画面 → ノード → 「Shell」（root）
set -euo pipefail
cd "$(dirname "$0")"
source ./vars.sh
SSH="ssh -i $HOST_KEY -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR"

# 1. lab-srv1：マネージャーからの SNMP（161/udp）をファイアウォールで受けなくする（再起動しても戻らない）
$SSH "$CI_USER@$SRV1_IP" 'sudo firewall-cmd -q --permanent --remove-port=161/udp; sudo firewall-cmd -q --reload'
# 2. lab-srv2：エージェントを止め、自動起動もやめる
$SSH "$CI_USER@$SRV2_IP" 'sudo systemctl stop hinemos_agent; sudo systemctl disable hinemos_agent >/dev/null 2>&1 || true'
# 3. lab-srv2：CPU を使い続けるサービス（暴走したバッチの代わり）を起動する
$SSH "$CI_USER@$SRV2_IP" 'sudo tee /etc/systemd/system/lab-batch.service >/dev/null <<UNIT
[Unit]
Description=nightly batch (lab)
[Service]
ExecStart=/bin/sh -c "while :; do :; done"
[Install]
WantedBy=multi-user.target
UNIT
sudo systemctl daemon-reload && sudo systemctl enable --now lab-batch >/dev/null 2>&1'
echo "障害を仕込みました。記事の Step 5 の表を埋めてください。"
