---
title: "Hinemos エージェントで Linux サーバーの中を監視する"
description: "監視される Linux サーバーに、閉じたネットワークのまま Hinemos エージェントと SNMP を入れる。CPU とログファイルを監視し、「監視の経路の異常」と「本当の異常」を切り分ける"
kind: handson
series: hinemos
status: todo
env: [proxmox]
tags: [hinemos, monitoring, linux, snmp, agent, troubleshooting]
pubDate: 2026-12-30
updatedDate: 2026-12-30
---

[前回](/handson/202612-hinemos-manager)は、マネージャーから ping を打つだけの監視でした。ping で分かるのは「返事をするか」だけで、**CPU が張り付いている・ログにエラーが出ている**といった、サーバーの中のことは分かりません。

今回は、監視される側の Linux サーバーに手を入れて、中を見られるようにします。Hinemos でサーバーの中を見る方法は2つあります。

| 方法 | 何を入れるか | 今回見るもの |
|---|---|---|
| **SNMP**（エージェントレス） | 監視される側に `snmpd`（OS の標準のソフト） | CPU 使用率 |
| **Hinemos エージェント** | 監視される側に Hinemos のエージェント（Java のプログラム） | エージェントが生きているか、ログファイルの中身 |

## このハンズオンのゴール

- 閉じたネットワークの Linux サーバーに、マニュアルどおりに Hinemos エージェントを入れられる
- 監視のために、**どちらのサーバーの、どのポート**を開ける必要があるかを説明できる
- リソース監視（SNMP）・Hinemos エージェント監視・ログファイル監視を作り、スコープにまとめられる
- 監視が「不明」「危険」になったとき、**監視の経路の問題か、サーバーの本当の問題か**を切り分けられる

## 所要時間と費用

| 項目 | 目安 |
|---|---|
| 所要時間 | 約90分（環境の準備に20分ほど。そのうち15分ほどはスクリプトを待つだけ） |
| 費用 | 0円 |

## 前提知識

- [Hinemos マネージャーを閉じたネットワークに構築する](/handson/202612-hinemos-manager)（オフラインでのパッケージの持ち込み、ノード・通知・監視・スコープ）
- [VM の作成をスクリプトにする](/handson/202612-vm-build-script)（作業PC の鍵 `lab_ed25519`）

## 公式マニュアルと一緒に進める

前回と同じ「Hinemos ver.7.2 基本機能マニュアル（Linux版マネージャ）」の rev7 を使います。各 Step の前に、次の章を読みます。

| Step | 先に読む章 | 読むときに見るところ |
|---|---|---|
| 準備 | 1.1.6 Hinemosを構成する機能（表 1-1-6-1） | どの監視にエージェントが要り、どれが要らないか（◎ と ○ の違い） |
| Step 1 | 2.2.9 ネットワークの要件 | エージェントとマネージャーの間の通信（8083/tcp と 24005/udp）、SNMP（161/udp）の向き |
| Step 2 | 2.2.5 Hinemosエージェントの要件、2.2.7 管理対象ノードの要件、2.3.11 Linux版Hinemosエージェントのインストール、2.4.3 Linux版エージェントサービスの起動・停止 | 必要なパッケージ、インストーラーが snmpd と rsyslog に何をするか、接続先マネージャーの指定 |
| Step 3 | 4.1.4.1 ノードの設定（SNMP 配下の項目）、4.1.3.4 エージェントの詳細、4.1.5.27 マネージャに接続されているエージェントを確認する | ノードとエージェントが結び付く条件 |
| Step 3（監視） | 5.1.4.9 Hinemosエージェント監視（真偽値）の設定、5.1.4.28 リソース監視(数値)の設定、5.1.4.29 ログファイル監視(文字列)の設定、5.1.4.4 監視共通の設定（文字列） | 文字列の監視の「判定」の作り方 |
| Step 4 | 4.1.5.15 スコープを作成する、4.1.5.17 スコープへノードを割当てる | ― |

### マニュアルに無い作業

| どこで | 作業 | 理由 | 本番では |
|---|---|---|---|
| 準備 | `setup-manager.sh` でマネージャーを自動で作る | 前回の Step 1・2 と同じ作業なので省く | マネージャーの構築手順（前回）どおりに行う |
| Step 2 | 集めたリポジトリを監視される側にも持ち込み、`dnf` で Java と net-snmp を入れる | 監視される側もインターネットに出られないため。エージェントの rpm は Java を入れてくれない（rpm に依存の情報が無い） | 社内のリポジトリにつながるならそこから入れる。つながらないなら同じことをする |
| Step 2 | 日本語の言語パックと `localectl` | エージェントは、インストールしたときの `LANG` を引き継ぐ（マニュアル 2.3.11 の手順4で `ja_JP.UTF-8` を確かめる） | OS を日本語で入れてあれば不要 |
| Step 1・2 | firewalld でポートを開ける | マニュアル 2.2.9 の通信を、OS で受け入れるための操作 | 同じことをする。途中にファイアウォールがあれば、その設定も依頼する |
| Step 3 | `logger` で試しのログを書く | ログファイル監視を試すため | 試験として行うなら、監視の担当者に伝えてから行う |
| Step 5 | `break.sh` で障害を仕込む | 切り分けの練習 | しない |

## 構成

```mermaid
flowchart LR
  PC["作業PC<br>ブラウザ・Tera Term"] --> H["Proxmox ホスト<br>（踏み台）"]
  H --- V30["vmbr30<br>172.30.0.0/24"]
  V30 --- M["VM 941 hinemos-mgr<br>172.30.0.40<br>マネージャー・Web クライアント"]
  V30 --- S1["VM 942 lab-srv1<br>172.30.0.41<br>エージェント・snmpd"]
  V30 --- S2["VM 943 lab-srv2<br>172.30.0.42<br>エージェント・snmpd"]
  V30 --- D["VM 949 lab-dl<br>172.30.0.49<br>ゲートウェイ 172.30.0.1"]
```

| VM | 役割 | インターネット |
|---|---|---|
| hinemos-mgr | Hinemos マネージャーと Web クライアント（`setup-manager.sh` が作る） | 出られない |
| lab-srv1 | 監視される側。エージェントの入れ方を手順どおりに体験する | 出られない |
| lab-srv2 | 監視される側。**自分で組み立てて**エージェントを入れる | 出られない |
| lab-dl | パッケージをそろえるダウンロード用 | 出られる |

今回の通信は、次の4つです。**矢印の先のサーバー**で、ファイアウォールを開ける必要があります。

```mermaid
flowchart LR
  A["エージェント<br>（lab-srv1・2）"] -- "8083/tcp<br>エージェントからの定期的な問い合わせ" --> M["マネージャー"]
  M -- "24005/udp<br>エージェントへの合図" --> A
  M -- "161/udp<br>SNMP の問い合わせ" --> S["snmpd<br>（lab-srv1・2）"]
  A -. "514/tcp<br>syslog の転送（今回は使わない）" .-> M
```

## 環境の準備

### 準備1：前回の環境を片付ける

前回の VM（931〜939）が残っていれば、先に撤去します。メモリが足りなくなるのを防ぐためです。テンプレート 9010・`vmbr30`・ホスト用の鍵は、そのまま使います。

**Proxmox の Shell**

```bash
# 前回のフォルダに移動する（無ければ、前回はすでに撤去済み）
cd /root/labs/202612-hinemos-manager
# 前回の VM を撤去する
bash destroy.sh
```

### 準備2：VM を4台作り、マネージャーを入れる

**Proxmox の Shell**

```bash
# このハンズオンのフォルダを作って移動する
mkdir -p /root/labs/202612-hinemos-agent-linux && cd /root/labs/202612-hinemos-agent-linux
# スクリプトをまとめて取ってくる
for f in vars.sh create.sh setup-manager.sh collect-packages.sh install-manager.sh break.sh destroy.sh; do curl -fsSLO https://raw.githubusercontent.com/koikoi1998/koikoi-blog-20260723/main/envs/202612-hinemos-agent-linux/$f; done
# CI_PASSWORD（コンソールログイン用）を変更する
nano vars.sh
# VM を作って起動する（5分ほど）
bash create.sh
# 前回の Step 1・2 をまとめて実行する（10〜15分）
bash setup-manager.sh
```

`create.sh` の最後に `完了。続けて bash setup-manager.sh を実行してください。`、`setup-manager.sh` の最後に次のように出れば完了です。

```
入れるもの: java-1.8.0-openjdk java-1.8.0-openjdk-devel vim-common unzip zip net-snmp net-snmp-libs net-snmp-utils sysstat lsof tcpdump wsmancli google-noto-sans-cjk-ttc-fonts glibc-langpack-ja-2.34-272.0.1.el9_8
...
80/tcp 514/tcp 162/udp 514/udp
完了。マネージャーの起動には1〜2分かかります。
Web 画面が応答するのを待っています（最大3分）...... → OK
完了。作業PC のブラウザで Web 画面を開き、初期パスワードを変えてください。
```

`setup-manager.sh` は、前回 Step 1・2 で手で行ったことを、そのまま順に実行しています。lab-dl で集めたリポジトリ（`/root/hinemos-offline-agent.tar`）には、今回は**エージェントの rpm** も入っています。監視される側に要る Java と net-snmp は、マネージャー用の一覧と依存に含まれているので、同じリポジトリを監視される側にも持ち込めます。

### 準備3：Tera Term で接続し、Web 画面に入る

1. Tera Term で `TERATERM_lab.ini` を読み込み、「設定」→「SSH転送」で次の5つを**追加**して、上書き保存する

| ローカルのポート | リッスン | リモート側ホスト | ポート | 行き先 |
|---|---|---|---|---|
| 41022 | 127.0.0.1 | 172.30.0.40 | 22 | hinemos-mgr の SSH |
| 41080 | 127.0.0.1 | 172.30.0.40 | 80 | Hinemos の Web 画面 |
| 42022 | 127.0.0.1 | 172.30.0.41 | 22 | lab-srv1 の SSH |
| 43022 | 127.0.0.1 | 172.30.0.42 | 22 | lab-srv2 の SSH |
| 49022 | 127.0.0.1 | 172.30.0.49 | 22 | lab-dl の SSH（今回は使わない） |

2. **Tera Term 1**：Proxmox ホストに root で SSH 接続する（踏み台。開いたままにする）
3. **Tera Term 2〜4**：`127.0.0.1` の `41022`（hinemos-mgr）・`42022`（lab-srv1）・`43022`（lab-srv2）に、ユーザー `labadmin`・鍵 `lab_ed25519` で接続する
4. 作業PC のブラウザで `http://127.0.0.1:41080/` を開き、ユーザー `hinemos`・パスワード `hinemos` でログインして、パスワードを変える（前回の Step 3 と同じ）
5. 「監視設定」パースペクティブの「監視設定[通知]」で、イベント通知 `EVENT-ALL` を作る（前回の Step 4 と同じ。重要度変化後の初回通知 `1`、情報・警告・危険・不明をすべてチェック）

> 前回の VM を作り直したので、Tera Term でホスト鍵の警告が出ることがあります。上書きして接続します。

## Step 1：マネージャーで、エージェントからの通信を受けられるようにする

### やること

エージェントは、自分からマネージャーの **8083/tcp** に定期的に問い合わせます。前回は使わなかったので、マネージャーのファイアウォールで閉じたままです。

**hinemos-mgr**

```bash
# root になる
sudo -i
# マネージャーが 8083 で待ち受けていることを確かめる
ss -ltn | grep ':8083'
# 今、ファイアウォールで開いているポートを表示する（8083 が無いことを確かめる）
firewall-cmd --list-ports
# エージェントからの通信（8083/tcp）を受け入れる
firewall-cmd --permanent --add-port=8083/tcp
# 反映する
firewall-cmd --reload
# もう一度表示する
firewall-cmd --list-ports
```

### 期待される結果

```
LISTEN 0      4096               *:8083            *:*
80/tcp 514/tcp 162/udp 514/udp
success
success
80/tcp 514/tcp 162/udp 514/udp 8083/tcp
```

### 何が起きているか

- **エージェントとマネージャーの通信は、エージェントから始まります。** エージェントは数十秒ごとにマネージャーの 8083 に「やることはあるか」を問い合わせ、監視の設定を受け取り、結果を送ります。マネージャーから見ると、**受ける**通信なので、マネージャー側で開けます。
- **24005/udp は逆向きで、監視される側で開けます**（Step 2）。マネージャーが「設定が変わったので、すぐ問い合わせて」とエージェントに合図を送るためのものです。閉じていても、エージェントは定期的に問い合わせるので監視は動きますが、設定の変更が届くまでに時間がかかります。
- マニュアル 2.2.9 の表の「HTTPS（8445）」は、エージェントとの通信を暗号化するときに使います。今回は HTTP のままです。

## Step 2：lab-srv1 にエージェントを入れる

### やること

**① 集めたリポジトリを lab-srv1 に持ち込む（Proxmox の Shell）**

```bash
# このハンズオンのフォルダに移動する
cd /root/labs/202612-hinemos-agent-linux
# setup-manager.sh が持ち出したリポジトリを、lab-srv1 の /root に展開する
ssh -i /root/.ssh/lab_hinemos -o StrictHostKeyChecking=accept-new labadmin@172.30.0.41 'sudo tar -C /root -xf -' < /root/hinemos-offline-agent.tar
```

結果の例：`Warning: Permanently added '172.30.0.41' (ED25519) to the list of known hosts.` と出て、ほかに何も出なければ成功です。

**② 必要なパッケージを入れる（lab-srv1）**

マニュアル 2.2.5.3 の必須の Java と、2.2.7.1 の監視される側に必要な net-snmp を入れます。入れ方は、前回のマネージャーと同じです。

```bash
# root になる
sudo -i
# 持ち込んだファイルが壊れていないか
cd /root/hinemos-offline && sha256sum --quiet -c SHA256SUMS && echo OK
# この VM の glibc の版を表示する（日本語の言語パックは、この版のものを入れる）
rpm -q --qf '%{VERSION}-%{RELEASE}\n' glibc
# 前に読んだリポジトリの目次が残っていれば捨てる
dnf clean all
# 以降の dnf を、持ち込んだリポジトリだけに向ける
DNF="dnf --disablerepo=* --repofrompath=offline,file:///root/hinemos-offline --setopt=offline.gpgcheck=0 --setopt=offline.metadata_expire=0"
# エージェントと SNMP に要るもの（マニュアル 2.2.5.3・表 2-2-5-5・表 2-2-7-1）と、glibc と同じ版の日本語の言語パック
PKGS="java-1.8.0-openjdk net-snmp net-snmp-libs net-snmp-utils glibc-langpack-ja-$(rpm -q --qf '%{VERSION}-%{RELEASE}' glibc)"
# まだ入っていないものだけを選ぶ（最後が glibc-langpack-ja-2.34-… と版付きになっていること）
NEED=$(for p in $PKGS; do rpm -q $p >/dev/null || echo $p; done); echo $NEED
# 入れる（弱い依存は入れない。Upgrading の欄が無いことを確かめてから y）
$DNF --setopt=install_weak_deps=False install $NEED
```

結果の例：

```
OK
2.34-272.0.1.el9_8
...
java-1.8.0-openjdk net-snmp net-snmp-libs net-snmp-utils glibc-langpack-ja-2.34-272.0.1.el9_8
...
Transaction Summary
=============================================================================
Install  1xx Packages

Is this ok [y/N]:
```

`No match for argument: glibc-langpack-ja-` と出たら、言語パックの版が空になっています（Tera Term を開き直して変数が消えた、など）。`DNF=` の行から実行し直します。

**③ エージェントを入れる（lab-srv1）**

マニュアル 2.3.11.3.1「接続先マネージャを指定して、Linux版Hinemosエージェントをインストールする」の手順どおり、`rpm -ivh` で入れます。依存するもの（Java）は②で入れてあります。

```bash
# OS の言語を日本語にする（エージェントは、インストール時の LANG を引き継ぐ）
localectl set-locale LANG=ja_JP.UTF-8
# 今のシェルにも反映する
export LANG=ja_JP.UTF-8
# 接続先のマネージャーを指定して、エージェントを入れる（マニュアル 2.3.11.3.1 の手順2）
HINEMOS_MANAGER=172.30.0.40 rpm -ivh hinemos-7.2-agent-7.2.0-1.el.noarch.rpm
# エージェントの言語が日本語になったか（手順4）
grep "export LANG" /opt/hinemos_agent/conf/hinemos_agent.cfg
# 接続先のマネージャーが入ったか（2.5.5.1 の Agent.properties）
grep ^managerAddress /opt/hinemos_agent/conf/Agent.properties
```

結果の例：

```
準備しています...              ################################# [100%]
更新中 / インストール中...
   1:hinemos-7.2-agent-0:7.2.0-1.el   ################################# [100%]
Redirecting to /bin/systemctl status rsyslog.service
Redirecting to /bin/systemctl restart rsyslog.service
Redirecting to /bin/systemctl start snmpd.service
export LANG=ja_JP.UTF-8
managerAddress=http://172.30.0.40:8083/HinemosWeb/
```

**④ インストーラーが変えたところを見る（lab-srv1）**

```bash
# snmpd の設定に追記された行（すべての情報を見せる設定）。ファイルのどこに入るかは決まっていないので、view の行をすべて表示する
grep -n '^view' /etc/snmp/snmpd.conf
# rsyslog に追加された、マネージャーへの転送の設定
grep -v '^#' /etc/rsyslog.d/rsyslog_hinemos_agent.conf | grep 172.30
# snmpd が動いているか
systemctl is-active snmpd
```

結果の例：

```
53:view    systemview    included   .1.3.6.1.2.1.1
54:view    systemview    included   .1.3.6.1.2.1.25.1.1
463:view	systemview	included   .1.3.6.1
*.info;mail.none;authpriv.none;cron.none		@@172.30.0.40:514
active
```

最初の2行は、もとからある設定（システムの名前と起動時間だけを見せる）です。**`.1.3.6.1` で終わる行**が、インストーラーが足したものです（行番号は環境によって違います）。この行が無ければ、マニュアル 2.5.2.8 の手順で足し、`systemctl restart snmpd` します。

**⑤ エージェントを起動し、ファイアウォールを開ける（lab-srv1）**

```bash
# エージェントを起動する（マニュアル 2.4.3.1 の手順）
service hinemos_agent start
# 動いているか
systemctl is-active hinemos_agent
# マネージャーからの SNMP の問い合わせ（161/udp）を受け入れる
firewall-cmd --permanent --add-port=161/udp
# マネージャーからエージェントへの合図（24005/udp）を受け入れる
firewall-cmd --permanent --add-port=24005/udp
# 反映して、開いているポートを表示する
firewall-cmd --reload && firewall-cmd --list-ports
```

結果の例：

```
Starting hinemos_agent (via systemctl):                    [  OK  ]
active
success
success
success
161/udp 24005/udp
```

**⑥ マネージャーから SNMP で値を取れるか確かめる（hinemos-mgr）**

```bash
# lab-srv1 の snmpd に、CPU の累計の時間を問い合わせる（コミュニティ名 public、バージョン 2c）
snmpwalk -v2c -c public 172.30.0.41 UCD-SNMP-MIB::systemStats | grep Raw | head -4
```

結果の例：

```
UCD-SNMP-MIB::ssCpuRawUser.0 = Counter32: 85400
UCD-SNMP-MIB::ssCpuRawNice.0 = Counter32: 3126
UCD-SNMP-MIB::ssCpuRawSystem.0 = Counter32: 59459
UCD-SNMP-MIB::ssCpuRawIdle.0 = Counter32: 697230
```

`Timeout: No Response from 172.30.0.41` と出たら、lab-srv1 の 161/udp が開いているか、snmpd が動いているかを確かめます。

### 期待される結果

- `systemctl is-active snmpd hinemos_agent` が2つとも `active`
- lab-srv1 の `firewall-cmd --list-ports` に `161/udp 24005/udp`
- hinemos-mgr からの `snmpwalk` で、CPU の値が返る

### 何が起きているか

- **エージェントの rpm は、依存するパッケージを宣言していません。** `rpm -qpR` で見ても、rpm そのものの機能しか出てきません。そのため `rpm -ivh` は Java が無くても成功し、起動したときに初めて動かないことが分かります。**マニュアル 2.2.5.3 の必須パッケージを先に入れる**のは、このためです。
- **インストーラーは、エージェントのほかに OS の設定を2つ変えます**（マニュアル 2.3.11.1）。
  - snmpd：初期の設定は、ごく一部の情報（システムの名前・起動時間）しか見せません。CPU やメモリを見られるように、すべての情報を見せる行を足して、snmpd を起動・自動起動にします。**snmpd を先に入れておかないと、この設定がされません**（後から入れたときは、マニュアル 2.5.2.8 の手順で足します）。
  - rsyslog：マネージャーの 514 に syslog を転送する設定を足します。`@@` は **TCP** で送るという意味です（`@` なら UDP）。マニュアルの例は `@` ですが、7.2 のインストーラーは `@@` で書きます。前回の 2.2.9 の「TCP 514 は無通信タイムアウトを無効に」という注意は、この転送のことです。今回は syslog の監視は作りません（「ネットワーク機器と Syslog」の回で扱います）。
- **SNMP のコミュニティ名 `public` は、合言葉です。** Oracle Linux の snmpd の初期の設定は、`public` を知っていれば**どこからでも**読める設定（`com2sec notConfigUser default public`）です。インストーラーがすべての情報を見せる設定を足したので、サーバーの中の情報（プロセスの一覧など）を誰でも読めます。本番では、コミュニティ名を推測されにくいものに変え、読めるのをマネージャーの IP だけにするか、認証と暗号化ができる **SNMP v3** を使います。
- 監視される側は、マニュアルの要件で SELinux を無効にする必要はありません（無効が必要なのはマネージャーと Web クライアントだけです）。lab-srv1 は SELinux が有効のままで動いています。

## Step 3：lab-srv1 をノードに登録し、3つの監視を作る

### やること

**① ノードを登録する（Web 画面）**

「リポジトリ」パースペクティブの「リポジトリ[ノード]」で「作成」し、次を入力して「登録」します。

| 項目 | 値 |
|---|---|
| ファシリティID | `lab-srv1` |
| ファシリティ名 | `lab-srv1` |
| プラットフォーム | `Linux` |
| IPv4のアドレス | `172.30.0.41` |
| ノード名 | `lab-srv1`（**OS のホスト名と同じにする**） |
| SNMP：ポート番号・コミュニティ名・バージョン | 初期値のまま（`161`・`public`・`2c`） |

**② エージェントがつながったか確かめる（Web 画面）**

「リポジトリ」パースペクティブの「リポジトリ[エージェント]」を開き、「更新」を押します。1〜2分待っても出なければ、もう一度「更新」を押します。

**③ 監視を3つ作る（Web 画面）**

「監視設定」パースペクティブの「監視設定[一覧]」で「作成」し、次の3つを作ります。通知はすべて `EVENT-ALL`、書いていない項目は初期値のままです。

| 監視の種類 | 監視項目ID | スコープ | 間隔 | アプリケーション | 判定など |
|---|---|---|---|---|---|
| Hinemosエージェント監視（真偽値） | `AGENT-SRV1` | `lab-srv1` | `1分` | `AGENT` | 初期値（OK なら情報、NG なら危険） |
| リソース監視（数値） | `CPU-SRV1` | `lab-srv1` | `1分` | `RESOURCE` | 監視項目「CPU使用率」。情報 `0`〜`80` 未満、警告 `80`〜`90` 未満、それ以外は危険 |
| ログファイル監視（文字列） | `LOG-SRV1` | `lab-srv1` | （設定できない） | `LOGFILE` | ディレクトリ `/var/log`、ファイル名 `messages`、ファイルエンコーディング `UTF-8`。「判定」で「追加」し、パターンマッチ表現 `.*ERROR.*`、条件に一致したら「処理する」、重要度「危険」 |

**④ 動きを確かめる（lab-srv1）**

「監視履歴[ステータス]」で、3つの監視が「情報」になってから（CPU は2回目の監視から値が出ます）、lab-srv1 で次を実行します。

```bash
# /var/log/messages に、ERROR を含む試しのログを書く
logger "ERROR lab test from lab-srv1"
# CPU を3分間使い続ける（1コアの VM なので、ほぼ 100% になる）
timeout 180 sh -c 'while :; do :; done'
```

`timeout` が動いている3分の間に、「監視履歴[ステータス]」を「更新」して見ます（[ステータス]は最後の1回の結果だけを表示し、[イベント]は重要度が変わったときに1件ずつ残ります）。終わったら「監視履歴[イベント]」も見ます。

### 期待される結果

| 監視 | 結果 |
|---|---|
| `AGENT-SRV1` | 情報のまま |
| `LOG-SRV1` | `logger` の直後に「危険」のイベントが1件。メッセージに `ERROR lab test from lab-srv1` が入っている |
| `CPU-SRV1` | 1〜2分後に「危険」、`timeout` が終わって1〜2分後に「情報」に戻る（間隔を `1分` にした場合。初期値の `5分` のままだと、5分間の平均になるので 60% ほどにしかならない） |

「リポジトリ[エージェント]」には、ファシリティID `lab-srv1` の行が出ます。

### 何が起きているか

- **ノードとエージェントは、ノード名（ホスト名）と IP の両方が一致したときに結び付きます**（マニュアル 4.1.3.4.2）。エージェントは起動するとマネージャーに「自分は誰か」を問い合わせ、マネージャーはノードの一覧から、ホスト名と IP が一致するノードを探します。**ノード名を打ち間違えると、エージェントは動いているのに、どのノードのものか分からず、監視が届きません。**
- **3つの監視は、それぞれ別の経路で値を取っています。**

| 監視 | 値の取り方 | 届かなくなる原因 |
|---|---|---|
| Hinemosエージェント監視 | エージェントが 8083 に問い合わせてきているか | エージェントの停止、マネージャーの 8083 が閉じている |
| リソース監視（SNMP） | マネージャーが 161/udp で snmpd に問い合わせる | snmpd の停止、監視される側の 161/udp が閉じている、コミュニティ名の違い |
| ログファイル監視 | エージェントがファイルを読み、合うものだけを送る | エージェントの停止 |

- **CPU 使用率は、差分で計算します。** snmpd が返すのは「起動してから CPU が何をしていた時間の累計」（`ssCpuRaw…`）です。マネージャーは前回の値との差から使用率を出すので、監視を作った直後の1回目は値が出ません。
- **ログファイル監視は、マネージャーではなくエージェントが判定します。** エージェントが `/var/log/messages` に書き足された行を読み、`.*ERROR.*` に合う行だけをマネージャーに送ります。ログの全部を送らないので、通信量が少なく済みます。

## Step 4：lab-srv2 にもエージェントを入れ、スコープで監視する

### やること

**ここからは自分で組み立てます。** 次のようにしてください。

1. lab-srv2（172.30.0.42）に、Step 2 と同じ手順でエージェントを入れ、SNMP で値を取れるようにする
2. lab-srv2 をノードに登録し、「リポジトリ[エージェント]」に出ることを確かめる
3. スコープ `LINUX-AGENT` を作り、`lab-srv1` と `lab-srv2` を割り当てる
4. `LINUX-AGENT` を対象にした監視を3つ（`AGENT-LINUX`・`CPU-LINUX`・`LOG-LINUX`）作る。設定は Step 3 と同じ
5. Step 3 の3つ（`…-SRV1`）を無効にする
6. 監視履歴[ステータス]で、2台 × 3つの監視が「情報」になっていることを確かめる

<details>
<summary>ヒント</summary>

- Step 2 の①は、宛先の IP を変えるだけです。②〜⑤は lab-srv2 で同じことをし、`HINEMOS_MANAGER` は同じ `172.30.0.40` です。
- ⑥の `snmpwalk` の宛先を lab-srv2 にして、値が返ることを確かめてから、ノードを登録します。
- ノード名は、lab-srv2 で `hostname -s` を実行した結果と同じにします。
- 監視の対象は、ノードではなくスコープを選べます（前回の Step 5）。

</details>

<details>
<summary>答えを見る（自分で書いてから開く）</summary>

**① Proxmox の Shell**

```bash
# リポジトリを lab-srv2 の /root に展開する
ssh -i /root/.ssh/lab_hinemos -o StrictHostKeyChecking=accept-new labadmin@172.30.0.42 'sudo tar -C /root -xf -' < /root/hinemos-offline-agent.tar
```

**② lab-srv2**

```bash
# root になる
sudo -i
# 持ち込んだファイルが壊れていないか
cd /root/hinemos-offline && sha256sum --quiet -c SHA256SUMS && echo OK
# この VM の glibc の版を表示する
rpm -q --qf '%{VERSION}-%{RELEASE}\n' glibc
# 古い目次を捨てる
dnf clean all
# dnf を持ち込んだリポジトリに向ける
DNF="dnf --disablerepo=* --repofrompath=offline,file:///root/hinemos-offline --setopt=offline.gpgcheck=0 --setopt=offline.metadata_expire=0"
# 入れるものの一覧
PKGS="java-1.8.0-openjdk net-snmp net-snmp-libs net-snmp-utils glibc-langpack-ja-$(rpm -q --qf '%{VERSION}-%{RELEASE}' glibc)"
# まだ入っていないものだけを選ぶ
NEED=$(for p in $PKGS; do rpm -q $p >/dev/null || echo $p; done); echo $NEED
# 入れる
$DNF --setopt=install_weak_deps=False install $NEED
# OS の言語を日本語にする
localectl set-locale LANG=ja_JP.UTF-8
# 今のシェルにも反映する
export LANG=ja_JP.UTF-8
# エージェントを入れる
HINEMOS_MANAGER=172.30.0.40 rpm -ivh hinemos-7.2-agent-7.2.0-1.el.noarch.rpm
# エージェントを起動する
service hinemos_agent start
# SNMP とエージェントへの合図を受け入れる
firewall-cmd --permanent --add-port=161/udp
# 同上
firewall-cmd --permanent --add-port=24005/udp
# 反映して表示する
firewall-cmd --reload && firewall-cmd --list-ports
```

**③ hinemos-mgr**

```bash
# lab-srv2 から CPU の値が取れるか
snmpwalk -v2c -c public 172.30.0.42 UCD-SNMP-MIB::systemStats | grep Raw | head -4
```

**④ Web 画面**

1. 「リポジトリ[ノード]」→「作成」：ファシリティID・ファシリティ名・ノード名 `lab-srv2`、プラットフォーム `Linux`、IPv4のアドレス `172.30.0.42` →「登録」
2. 「リポジトリ[エージェント]」で「更新」し、`lab-srv2` が出ることを確かめる
3. 「リポジトリ[スコープ]」で一番上のスコープを選んで「作成」：ファシリティID・ファシリティ名 `LINUX-AGENT` →「登録」。`LINUX-AGENT` を選んで「割当て」→ `lab-srv1` と `lab-srv2` を選ぶ
4. 「監視設定[一覧]」で、Step 3 の表のスコープを `LINUX-AGENT`、監視項目IDを `AGENT-LINUX`・`CPU-LINUX`・`LOG-LINUX` にして3つ作る
5. `AGENT-SRV1`・`CPU-SRV1`・`LOG-SRV1` を選び、「無効」にする

</details>

### 期待される結果

監視履歴[ステータス]に、`AGENT-LINUX`・`CPU-LINUX`・`LOG-LINUX` が、lab-srv1 と lab-srv2 の2行ずつ、計6行「情報」で出ます（`LOG-LINUX` は、合う行が書かれるまでステータスに出ないことがあります）。lab-srv2 で `logger "ERROR lab test from lab-srv2"` を実行すると、`LOG-LINUX` の「危険」のイベントが出ます。

### 何が起きているか

- **エージェントを入れる作業は、サーバーが何台あっても同じです。** 違うのは宛先の IP とノード名だけなので、台数が多い環境では、手順をスクリプトにするか、マニュアル 2.3.11.3 の「環境構築機能」（マネージャーから SSH でまとめて入れる機能）を使います。
- **監視をスコープに対して作っておくと、新しいサーバーは「エージェントを入れてスコープに割り当てる」だけで、同じ監視がかかります。** 監視の設定を増やさずに済みます。

## Step 5：「不明」「危険」が、経路の問題か本当の問題かを切り分ける

### やること

障害を3つ仕込みます。**コマンドは示しません。** 表を埋め、1つ直すたびに、**予想 → 確かめたコマンドや画面 → 原因 → 直したこと**をメモに残します。

**Proxmox の Shell**

```bash
# このハンズオンのフォルダに移動する
cd /root/labs/202612-hinemos-agent-linux
# 障害を仕込む（中身は答えなので、先に読まない）
bash break.sh
```

3〜5分待ってから、監視履歴を見ます。

| 確かめること | 最初 | 直した後 |
|---|---|---|
| lab-srv1 の `CPU-LINUX` が「情報」 | | |
| lab-srv2 の `AGENT-LINUX` が「情報」 | | |
| lab-srv2 で `logger "ERROR lab test"` を実行すると、`LOG-LINUX` のイベントが出る | | |
| lab-srv2 の `CPU-LINUX` が「情報」 | | |

各障害について、**それは監視の経路の問題か（サーバーは正常なのに値が取れない）、サーバーの本当の問題か**も書きます。

<details>
<summary>ヒント：考え方</summary>

- 「不明」は「値が取れなかった」、「危険」は「値は取れて、悪かった」という意味です。どちらなのかで、調べる場所が変わります。
- Step 3 の「3つの監視の値の取り方」の表を見て、その経路の途中にある部品（サービス・ファイアウォール）を、マネージャー側から順に確かめます。
- マネージャーから `snmpwalk` を打てば、SNMP の経路を Hinemos の外で確かめられます。
- サーバーの中で何が CPU を使っているかは、`top` で見られます。

</details>

### 期待される結果

4つとも直せたら、答えを確かめます。

<details>
<summary>lab-srv1 の CPU が「不明」になった原因（経路の問題）</summary>

lab-srv1 の **ファイアウォールから 161/udp が外されていました**。snmpd は動いていて、サーバーは正常です。マネージャーの問い合わせが届かないので、「値が取れない＝不明」になります。

**hinemos-mgr**

```bash
# SNMP で問い合わせる（届かなければ、しばらくして Timeout と出る）
snmpwalk -v2c -c public 172.30.0.41 UCD-SNMP-MIB::systemStats | head -2
```

**lab-srv1**

```bash
# snmpd が動いているか（動いている）
systemctl is-active snmpd
# 開いているポートを表示する（161/udp が無い）
sudo firewall-cmd --list-ports
# 161/udp を開け直す
sudo firewall-cmd --permanent --add-port=161/udp
# 反映する
sudo firewall-cmd --reload
```

開け直しても、すぐには「情報」に戻りません。次の監視の時刻まで待つうえに、CPU 使用率は前回の値との差で計算するので、値が出るまでに監視2回分ほどかかります（[補足01](/handson/202612-hinemos-agent-linux/notes/01-cpu-usage)）。画面は「更新」を押すか、少し待ってから見直します。

`snmpd` が動いていて、ローカルからは値が取れるのに、マネージャーからは取れない、という状態は「途中で止められている」のサインです。本番では、サーバーのファイアウォールだけでなく、途中のファイアウォールや、snmpd の設定で許可している送信元も疑います。

</details>

<details>
<summary>lab-srv2 のエージェント監視が「危険」で、ログのイベントも出ない原因（経路の問題）</summary>

lab-srv2 の **エージェントが止められ、自動起動も外されていました**。サーバーは動いていますが、エージェントが問い合わせてこないので、エージェント監視が「危険」になり、エージェントが読んでいたログファイル監視も止まります。

**lab-srv2**

```bash
# エージェントの状態を表示する（inactive）
systemctl is-active hinemos_agent
# 起動し、自動起動にも戻す
sudo systemctl enable --now hinemos_agent
# 自動起動になっているか（enabled）
systemctl is-enabled hinemos_agent
```

`service hinemos_agent start` だけでは、起動はしても自動起動は外れたままです。次にサーバーを再起動したとき、また同じ障害になります。**止められていたサービスを戻すときは、自動起動も確かめます。**

ログファイル監視は、**エージェントが止まっている間に書かれた行を、後から送ることはありません**。エージェントは起動したとき、すでにあるファイルを**末尾から**読み始めるためです（マニュアル 5.1.3.3.11「ファイルの読み込み開始位置について」）。「エラーのイベントが無い」は「エラーが無い」とは限らず、エージェント監視が「危険」の間は、ログの監視も止まっていると考えます。エージェント監視を必ず一緒に作るのは、このためです。

</details>

<details>
<summary>lab-srv2 の CPU が「危険」になった原因（本当の問題）</summary>

lab-srv2 で **CPU を使い続けるサービス `lab-batch`（暴走したバッチの代わり）が動いていました**。値は正しく取れていて、サーバーの CPU が本当に張り付いています。

**lab-srv2**

```bash
# CPU を使っているプロセスを上から表示する（sh が 100% 近い）
top -bn1 -o %CPU | head -12
# そのプロセスが、どのサービスから起動されたかを表示する（lab-batch.service）
systemctl status $(pgrep -f 'while :' | head -1) --no-pager | head -3
# サービスを止め、自動起動を外す
sudo systemctl disable --now lab-batch
```

本番では、止める前に**そのバッチの担当者に確認**します。暴走に見えても、時間のかかる正当な処理のことがあるからです。監視の担当としては、「いつから・どのプロセスが・どれだけ」を伝えられるようにしておきます。

</details>

### 何が起きているか

- **「不明」は監視の経路、「危険」はサーバーの中身**から調べ始めます。今回の4つのうち3つは、サーバーそのものは正常で、監視の経路（ファイアウォール・エージェント）の問題でした。
- 経路の問題は、**Hinemos の外で同じ経路を試す**と早く切り分けられます。SNMP なら `snmpwalk`、エージェントなら `systemctl` と `ss`、前回の Ping なら `ping` です。
- **監視の部品も監視されるべき部品です。** エージェント監視が無ければ、エージェントが止まってもログの監視が黙るだけで、誰も気づきません。

## 撤去の前に：考えてみる問い

（🔍 は環境で確かめられる問い。撤去の前に取り組む）

まず何も見ずに自分の答えをメモに書き、そのあとで確かめたり調べたりします。

- 🔍 Step 3 で、ノード名を `lab-srv1` ではなく `labsrv1` と登録していたら、何が起きるでしょうか。「リポジトリ[エージェント]」と、3つの監視のそれぞれはどうなるでしょうか。
- 🔍 lab-srv1 の 24005/udp を閉じても、エージェント監視とログファイル監視は動き続けるでしょうか。動くとしたら、何が困るでしょうか。
- 🔍 lab-srv1 の snmpd を止めたとき、`CPU-LINUX` は「不明」と「危険」のどちらになるでしょうか。Ping 監視で相手を止めたとき（前回）と比べて、何が違うでしょうか。
- 本番で、コミュニティ名 `public` のまま SNMP を使うと、何が困るでしょうか。どう変えますか。
- サーバーが何百台もあるとき、エージェントのインストールとノードの登録を、どうやって漏れなく進めますか。

## 撤去

### VM を削除する

**Proxmox の Shell**

```bash
# このハンズオンのフォルダに移動する
cd /root/labs/202612-hinemos-agent-linux
# VM 4台・snippets・持ち出した tar を削除し、残っていないか表示する
bash destroy.sh
```

```
VM 941: 停止・削除
VM 942: 停止・削除
VM 943: 停止・削除
VM 949: 停止・削除
...
==> 確認（何も表示されなければ撤去完了）
```

「確認」の下に何も表示されなければ完了です。念のため、VM の一覧でも確かめます。

**Proxmox の Shell**

```bash
# 941・942・943・949 が無いことを確かめる（9000・9010・9100 は残っていてよい）
qm list
```

### 残すもの

| 残すもの | 理由 |
|---|---|
| テンプレート 9010（Oracle Linux 9） | シリーズの次の回で使う |
| 内部ブリッジ `vmbr30` | シリーズの次の回で使う。不要になったら `envs/proxmox-nat/remove-nat-bridge.sh` で元に戻す |
| ホスト用の鍵 `/root/.ssh/lab_hinemos` | シリーズの次の回で使う |
