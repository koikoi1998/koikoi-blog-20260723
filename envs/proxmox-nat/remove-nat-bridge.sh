#!/usr/bin/env bash
# setup-nat-bridge.sh で作った NAT 用ブリッジを取り除き、ホストのネットワーク設定を元に戻す。
# 先に、このブリッジにつないだ VM をすべて撤去しておくこと。
# 実行場所: Proxmox の Web 画面 → ノード → 「Shell」（root）
set -euo pipefail

NAT_BRIDGE=vmbr30               # setup-nat-bridge.sh と同じ値にする

CONF=/etc/network/interfaces
BEGIN="# >>> lab NAT bridge $NAT_BRIDGE (envs/proxmox-nat)"
END="# <<< lab NAT bridge $NAT_BRIDGE"

if grep -l "bridge=$NAT_BRIDGE" /etc/pve/qemu-server/*.conf 2>/dev/null; then
  echo "上の VM がまだ $NAT_BRIDGE につながっています。先に撤去してください。"
  exit 1
fi
grep -qF "$BEGIN" "$CONF" || { echo "$CONF に $NAT_BRIDGE の設定がありません。何もしません。"; exit 0; }

cp -a "$CONF" "$CONF.bak-$(date +%Y%m%d-%H%M%S)"
# ブリッジを下ろす（post-down で NAT のルールも消える）
ifdown "$NAT_BRIDGE"
# 印の行から印の行までと、その直前の空行を消す
sed -i "/^$(printf '%s' "$BEGIN" | sed 's/[][\/.^$*]/\\&/g')\$/,/^$(printf '%s' "$END" | sed 's/[][\/.^$*]/\\&/g')\$/d" "$CONF"
sed -i -e :a -e '/^\n*$/{$d;N;ba' -e '}' "$CONF"
ifreload -a
# 転送（ip_forward）は、ほかの NAT（別に作ったブリッジなど）が使っているかもしれないので、残っている NAT のルールが無いときだけ 0 に戻す
if iptables -t nat -S POSTROUTING | grep -q MASQUERADE; then
  echo "ほかの NAT のルールが残っているので、ip_forward はそのままにします"
else
  sysctl -w net.ipv4.ip_forward=0
fi

echo "==> 確認（何も表示されなければ完了）"
ip -br link show "$NAT_BRIDGE" 2>/dev/null || true
grep -n "$NAT_BRIDGE" "$CONF" || true
iptables -t nat -S POSTROUTING | grep MASQUERADE || true
