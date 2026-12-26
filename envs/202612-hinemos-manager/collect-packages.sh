#!/usr/bin/env bash
# インターネットにつながる Oracle Linux 9（RHEL 9 でも可）の VM で、Hinemos マネージャーと Web クライアントに必要な
# パッケージを集め、持ち込める「ローカルのリポジトリ」（フォルダ1つ）にする。
# 実行場所: ダウンロード用の VM（インストール先と同じ OS・同じ版）。root で実行する
set -euo pipefail

# ===== 環境に合わせて変更する値 =====
OUT=/root/hinemos-offline
# Hinemos のパッケージ（GitHub のリリース）。マネージャーはリリース番号2（v7.2.0_2）が最新。
# Web クライアントはリリース番号2で更新されていないので、v7.2.0 のものを使う
MANAGER_RPM_URL=https://github.com/hinemos/hinemos/releases/download/v7.2.0_2/hinemos-7.2-manager-7.2.0-2.el9.x86_64.rpm
WEB_RPM_URL=https://github.com/hinemos/hinemos/releases/download/v7.2.0/hinemos-7.2-web-7.2.0-1.el9.x86_64.rpm
# マニュアル 2.2.1.3・2.2.2.3 の必須・推奨パッケージと、このハンズオンで使うもの（メール・ファイアウォール・日本語）
PACKAGES="java-1.8.0-openjdk java-1.8.0-openjdk-devel vim-common tar unzip zip net-snmp net-snmp-utils sysstat
lsof tcpdump wsmancli google-noto-sans-cjk-ttc-fonts glibc-langpack-ja postfix s-nail firewalld"
# ====================================

mkdir -p "$OUT"
cd "$OUT"

echo "==> Hinemos のパッケージ"
curl -fsSLO "$MANAGER_RPM_URL"
curl -fsSLO "$WEB_RPM_URL"

echo "==> ① このVMに入れるとしたら必要になるもの（すでに入っている部品の更新も含む）"
# インストール先と同じテンプレートから作った VM なら、インストール先で必要になるものと同じになる。
# 例: glibc-langpack-ja を入れると glibc が新しくなり、すでに入っている glibc-langpack-en も一緒に更新が必要になる
dnf -y -q install --downloadonly --downloaddir="$OUT" $PACKAGES

echo "==> ② 依存するものを、このVMに入っているかどうかに関係なく、すべて"
# ①だけだと、このVMとインストール先で入っているものが違うときに足りなくなる。両方集めておけば安全
dnf -y -q install dnf-plugins-core createrepo_c
dnf -q download --resolve --alldeps --destdir "$OUT" $PACKAGES

echo "==> ③ glibc の仲間（言語パックなど）の最新版"
# glibc と言語パック（glibc-langpack-*）は、必ず同じ版にそろえる決まりがある。
# 日本語の言語パックで glibc が新しくなると、インストール先に入っている英語の言語パックなども一緒に新しくする必要がある
dnf -q download --arch x86_64 --arch noarch --destdir "$OUT" $(rpm -qa --qf '%{NAME}\n' 'glibc*' | sort -u)

echo "==> リポジトリの目次（repodata）と、持ち込み後に照合するためのハッシュ"
createrepo_c -q "$OUT"
find . -type f ! -name SHA256SUMS -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS

echo "完了: $OUT（$(ls "$OUT"/*.rpm | wc -l) 個の rpm、$(du -sh "$OUT" | cut -f1)）"
