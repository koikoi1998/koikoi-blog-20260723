#!/usr/bin/env bash
# 持ち込んだローカルのリポジトリから、Hinemos マネージャーと Web クライアントを入れて起動する。
# インターネットにはつながなくてよい。SELinux は事前に無効にしておく（要再起動）。
# 実行場所: Hinemos マネージャーにする VM。root で実行する
set -euo pipefail

# ===== 環境に合わせて変更する値 =====
REPO_DIR=/root/hinemos-offline
# collect-packages.sh と同じ一覧（日本語の言語パックは、この VM の glibc と同じ版）
MANUAL_PACKAGES="java-1.8.0-openjdk java-1.8.0-openjdk-devel vim-common tar unzip zip net-snmp net-snmp-utils
sysstat lsof tcpdump wsmancli google-noto-sans-cjk-ttc-fonts"
EXTRA_PACKAGES="glibc-langpack-ja-$(rpm -q --qf '%{VERSION}-%{RELEASE}' glibc)"
# 外から受ける通信（Web 画面・Syslog・SNMP トラップ）。今回はエージェントを使わないので 8083/tcp は開けない
OPEN_PORTS="80/tcp 514/tcp 514/udp 162/udp"
# ====================================

[[ "$(getenforce)" == "Disabled" ]] || { echo "SELinux が無効になっていません（getenforce: $(getenforce)）"; exit 1; }

echo "==> 持ち込んだファイルが壊れていないか"
(cd "$REPO_DIR" && sha256sum --quiet -c SHA256SUMS)

# 前に読んだ目次が残っていると、持ち込み直した新しいパッケージが見えないので、捨ててから毎回読み直す
dnf -q clean all
DNF="dnf -y -q --disablerepo=* --repofrompath=offline,file://$REPO_DIR --setopt=offline.gpgcheck=0 --setopt=offline.metadata_expire=0"

echo "==> 依存パッケージ（弱い依存は入れない）"
# すでに入っているもの（テンプレートの tar など）は外す。一覧をそのまま渡すと、新しい版に更新されるため
NEED=$(for p in $MANUAL_PACKAGES $EXTRA_PACKAGES; do rpm -q "$p" >/dev/null || echo "$p"; done)
echo "入れるもの: $NEED"
$DNF install --setopt=install_weak_deps=False $NEED

echo "==> 日本語のロケール（Hinemos はインストール時の LANG を引き継ぐ）"
localectl set-locale LANG=ja_JP.UTF-8
localectl status | grep "System Locale"
export LANG=ja_JP.UTF-8

echo "==> Hinemos マネージャーと Web クライアント"
$DNF install --setopt=install_weak_deps=False hinemos-*-manager hinemos-*-web

echo "==> 起動"
systemctl enable --now firewalld
systemctl start hinemos_manager hinemos_web

echo "==> ファイアウォール"
for p in $OPEN_PORTS; do firewall-cmd -q --permanent --add-port="$p"; done
firewall-cmd -q --reload
firewall-cmd --list-ports

echo "完了。マネージャーの起動には1〜2分かかります。"
