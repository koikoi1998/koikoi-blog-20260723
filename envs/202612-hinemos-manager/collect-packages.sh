#!/usr/bin/env bash
# インターネットにつながる RHEL 9 系の VM で、Hinemos マネージャーと Web クライアントに必要な
# パッケージを集め、持ち込める「ローカルのリポジトリ」（フォルダ1つ）にする。
# 実行場所: ダウンロード用の VM（インストール先と同じ OS・同じ版）。root で実行する
set -euo pipefail

# ===== 環境に合わせて変更する値 =====
HINEMOS_VERSION=7.2.0
OUT=/root/hinemos-offline
# Hinemos の必須・推奨パッケージと、このハンズオンで使うもの（メール・ファイアウォール・日本語）
PACKAGES="java-1.8.0-openjdk vim-common tar unzip zip net-snmp net-snmp-utils sysstat lsof tcpdump
google-noto-sans-cjk-ttc-fonts glibc-langpack-ja postfix s-nail firewalld"
# ====================================

MINOR=${HINEMOS_VERSION%.*}
EL=el$(rpm -E %rhel)
URL=https://github.com/hinemos/hinemos/releases/download/v$HINEMOS_VERSION

dnf -y -q install dnf-plugins-core createrepo_c
mkdir -p "$OUT"
cd "$OUT"

echo "==> Hinemos のパッケージ"
for c in manager web; do
  curl -fsSLO "$URL/hinemos-$MINOR-$c-$HINEMOS_VERSION-1.$EL.x86_64.rpm"
done

echo "==> 依存パッケージ（このVMに入っているものも含めて、すべて）"
# --alldeps が無いと、このVMにすでに入っている部品は集められず、インストール先で足りなくなることがある
dnf -q download --resolve --alldeps --destdir "$OUT" $PACKAGES

echo "==> リポジトリの目次（repodata）と、持ち込み後に照合するためのハッシュ"
createrepo_c -q "$OUT"
find . -type f ! -name SHA256SUMS -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS

echo "完了: $OUT（$(ls "$OUT"/*.rpm | wc -l) 個の rpm、$(du -sh "$OUT" | cut -f1)）"
