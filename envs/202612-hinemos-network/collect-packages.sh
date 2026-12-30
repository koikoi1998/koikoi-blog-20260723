#!/usr/bin/env bash
# インターネットにつながる Oracle Linux 9（RHEL 9 でも可）の VM で、Hinemos マネージャー・Web クライアント・Linux 版エージェントに
# 必要なパッケージを集め、持ち込める「ローカルのリポジトリ」（フォルダ1つ）にする。
# 実行場所: ダウンロード用の VM（インストール先と同じ OS・同じ版）。root で実行する
set -euo pipefail

# ===== 環境に合わせて変更する値 =====
OUT=/root/hinemos-offline
# Hinemos のパッケージ（GitHub のリリース）。マネージャーはリリース番号2（v7.2.0_2）が最新。
# Web クライアントはリリース番号2で更新されていないので、v7.2.0 のものを使う
MANAGER_RPM_URL=https://github.com/hinemos/hinemos/releases/download/v7.2.0_2/hinemos-7.2-manager-7.2.0-2.el9.x86_64.rpm
WEB_RPM_URL=https://github.com/hinemos/hinemos/releases/download/v7.2.0/hinemos-7.2-web-7.2.0-1.el9.x86_64.rpm
# Linux 版エージェント（RHEL・Oracle Linux 共通の noarch）。リリース番号2では更新されていない
AGENT_RPM_URL=https://github.com/hinemos/hinemos/releases/download/v7.2.0/hinemos-7.2-agent-7.2.0-1.el.noarch.rpm
# マニュアル 2.2.1.3・2.2.2.3・表 2-2-1-4・表 2-2-1-5 の必須・推奨パッケージ（Java は OpenJDK を選ぶ）。
# エージェント（2.2.5.3・表 2-2-5-5）と監視される側（表 2-2-7-1）に要る java-1.8.0-openjdk・net-snmp・net-snmp-libs・
# net-snmp-utils も、この一覧と依存に含まれる
MANUAL_PACKAGES="java-1.8.0-openjdk java-1.8.0-openjdk-devel vim-common tar unzip zip net-snmp net-snmp-libs net-snmp-utils
sysstat lsof tcpdump wsmancli google-noto-sans-cjk-ttc-fonts"
# マニュアルに無いが足すもの（理由は README と記事の Step 1 の表）
#   glibc-langpack-ja : マニュアルの要件「LANG=ja_JP.UTF-8」のための日本語の言語データ。
#                       インストール先の glibc と同じ版にそろえ、OS の既存のパッケージを更新しないようにする
GLIBC_VER=$(rpm -q --qf '%{VERSION}-%{RELEASE}' glibc)
EXTRA_PACKAGES="glibc-langpack-ja-$GLIBC_VER"
PACKAGES="$MANUAL_PACKAGES $EXTRA_PACKAGES"
# ====================================

mkdir -p "$OUT"
cd "$OUT"

echo "==> Hinemos のパッケージ"
curl -fsSLO "$MANAGER_RPM_URL"
curl -fsSLO "$WEB_RPM_URL"
curl -fsSLO "$AGENT_RPM_URL"

echo "==> ① この VM に入れるとしたら必要になるもの（弱い依存は入れない）"
# インストール先と同じテンプレートから作った VM なら、インストール先で必要になるものと同じになる
dnf -y -q install --downloadonly --downloaddir="$OUT" --setopt=install_weak_deps=False $PACKAGES

echo "==> ② 依存するものを、この VM に入っているかどうかに関係なく、すべて（保険）"
# ①だけだと、この VM とインストール先で入っているものが少し違うときに足りなくなる
dnf -y -q install dnf-plugins-core createrepo_c
dnf -q download --resolve --alldeps --arch x86_64 --arch noarch --destdir "$OUT" $PACKAGES

echo "==> リポジトリの目次（repodata）と、持ち込み後に照合するためのハッシュ"
createrepo_c -q "$OUT"
find . -type f ! -name SHA256SUMS -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS

echo "glibc の版: $GLIBC_VER（インストール先の rpm -q glibc と同じであること）"
echo "完了: $OUT（$(ls "$OUT"/*.rpm | wc -l) 個の rpm、$(du -sh "$OUT" | cut -f1)）"
