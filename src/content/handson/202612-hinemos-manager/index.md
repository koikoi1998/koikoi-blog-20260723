---
title: "Hinemos マネージャーを閉じたネットワークに構築し、監視と通知の流れをつかむ"
description: "インターネットに出られないサーバーに、持ち込んだパッケージだけで Hinemos を入れる。ノードの登録・Ping 監視・メール通知を作り、サーバーを止めて通知が届くまでの流れを確かめる"
kind: handson
series: hinemos
status: done
env: [proxmox]
tags: [hinemos, monitoring, linux, rhel, offline-install, troubleshooting]
pubDate: 2026-12-25
updatedDate: 2026-12-30
---

Hinemos は、**監視・ログの収集・ジョブの自動実行**を1つの画面でまとめて扱える運用管理ソフトです。国産のオープンソースで、日本語の資料が多いのが特徴です。このシリーズでは、Hinemos を構築から移行の段取りまで一通り触ります。

1回目は、Hinemos の中心になる**マネージャー**を建てます。監視サーバーは業務のネットワークの内側に置かれ、インターネットに出られないことがよくあります。そこで今回は、**インターネットに出られないサーバーに、別の場所でそろえたパッケージを持ち込んで入れる**ところから始めます。

## このハンズオンのゴール

- インターネットに出られないサーバーに、必要なパッケージを漏れなく持ち込んで入れられる
- Hinemos のマネージャー・Web クライアント・内部の DB がそれぞれ何をしていて、どのポートで待ち受けるかを説明できる
- ノードの登録 → 監視の設定 → 通知 → 監視履歴、という Hinemos の基本の流れで、Ping 監視とメール通知を作れる
- 「画面に入れない」「監視が異常なのにサーバーは動いている」「メールが来ない」を、どこが原因か切り分けられる

## 所要時間と費用

| 項目 | 目安 |
|---|---|
| 所要時間 | 約90分（初回だけ、環境の準備に20分ほど） |
| 費用 | 0円（Hinemos はオープンソース。Oracle Linux も無償） |

## 前提知識

- [VM の作成をスクリプトにする](/handson/202612-vm-build-script)（cloud-init テンプレートからの VM の作成、作業PC の鍵 `lab_ed25519`）
- [Linux ルーターのハンズオン](/handson/202612-linux-router-basics#準備4作業pc-から-tera-term-で-ssh-接続する)（Tera Term の SSH 転送、`TERATERM_lab.ini`）

## 公式マニュアルと一緒に進める

このシリーズでは、**各 Step の前に公式マニュアルの該当の章を読み、それから手を動かします**。記事の手順はマニュアルを短くまとめたものなので、要件や注意事項はマニュアルの方が詳しく、版が上がったときもマニュアルが正です。

使うのは「Hinemos ver.7.2 基本機能マニュアル（Linux版マネージャ）」です。[GitHub の v7.2.0_2 のリリース](https://github.com/hinemos/hinemos/releases/tag/v7.2.0_2)の Assets にある `ja_Base_Linux_7.2_rev7.pdf`（最新の版）を、作業PC に保存しておきます。全部を読む必要はなく、下の表の章だけで十分です。章の番号は rev7 のものです（版によって番号がずれることがあります）。

| Step | 先に読む章 | 読むときに見るところ |
|---|---|---|
| 準備・Step 1 | 2.2.1 Hinemosマネージャの要件、2.2.2 Hinemos Webクライアントの要件 | 必須のパッケージ、SELinux、メモリ、ウイルス対策ソフトの注意 |
| Step 2 | 2.3.1 Hinemosマネージャのインストール、2.3.5 Hinemos Webクライアントのインストール、2.4.1・2.4.2 サービスの起動・停止 | インストーラーが何をするか（SELinux の確認、ユーザーの作成、snmpd の設定、DB の初期化）。2.3.3・2.3.7 の「同居環境」は、**古い版の Hinemos が入っているサーバーに 7.2 を追加で入れる**ときの手順で、今回は使わない |
| Step 2（ポート） | 2.2.9 ネットワークの要件 | どこからどこへ、どのポートでつながるか |
| Step 3 | 3.1.1 Hinemosクライアントを利用するには、3.1.4 パースペクティブの表示方法、4.3.5.4 ユーザのパスワードを変更する | 接続先URL の意味、初期のユーザーとパスワード |
| Step 4 | 4.1.5.1 ノード情報を作成する、4.4.4.1 全通知種別共通の設定、4.4.4.3・4.4.4.4 イベント通知・メール通知の設定、5.1.4.11 PING監視(数値)の設定 | 通知の抑制（初回通知のカウント、二回目以降の通知）、PING 監視の判定の初期値 |
| Step 4（メール） | 4.4.2.1.1 メール通知を実行するための前提条件、4.4.8.3.2 メール通知の送信先サーバを設定する、4.5.5.10 Hinemosプロパティを変更する | `mail.smtp.host` などの Hinemos プロパティ |
| Step 5 | 4.1.5.15 スコープを作成する、4.1.5.17 スコープへノードを割当てる | スコープの階層 |

### マニュアルに無い作業

記事には、マニュアルに書かれていない作業も入っています。理由と、本番でも同じことをするかの一覧です。

| どこで | 作業 | 理由 | 本番では |
|---|---|---|---|
| 準備1〜4 | Proxmox のブリッジ・テンプレート・VM の作成、Tera Term の転送 | ラボの環境づくり | 社内の仮想基盤の手順で、OS をインストールしたサーバーを用意する |
| Step 1 | パッケージを別の VM で集めて持ち込む | インストール先がインターネットに出られないため | インストール先が社内のリポジトリにつながるなら不要。つながらないなら同じことをする |
| 準備3 | メールサーバー（lab-mail）を自動で用意する | ラボには社内のメールサーバーが無いため。本番のメールサーバーの代わり | 作らない。社内のメールサーバーを使う（その担当者に、Hinemos から送ってよいかを確認する） |
| Step 1・2 | 日本語の言語パック・firewalld | Step 1 の表のとおり | Step 1 の表のとおり |
| Step 2 | `localectl` で OS の言語を日本語にする | マニュアルの「`LANG` が `ja_JP.UTF-8`」を満たすための OS の操作 | OS を日本語でインストールしてあれば不要 |
| Step 2 | firewalld でポートを開ける | マニュアル 2.2.9 のポートを、OS で受け入れるための操作 | 同じことをする。開けるポートは、社内のルールとマニュアル 2.2.9 から決める |
| Step 4 | `curl` で、マネージャーからメールサーバーに試しのメールを送る | Hinemos の設定の前に、マネージャーからメールサーバーの 25 番に届くかの確認 | メールサーバーの担当者と、Hinemos から届くかを確認する |
| Step 4 | `qm shutdown` で監視される側を止める | 障害を起こして通知を確かめるため | 試験として行う場合は、止めてよいサーバーかを事前に調整する |
| Step 6 | `break.sh` で障害を仕込む | 切り分けの練習 | しない |

読みながら、**マニュアルと記事で違うところ**（版による違い、ラボ用に省いたところ）をメモに残しておくと、あとで自分の手順書を作るときにそのまま使えます。

## シリーズの予定

| テーマ | 内容 |
|---|---|
| **構築と基本の流れ（今回）** | **マネージャーの構築と、監視・通知の基本の流れ** |
| サーバーの監視（Linux） | Linux にエージェントと SNMP を入れ、CPU・ログファイルを監視する |
| ネットワーク機器と Syslog | CML の機器を、監視用のネットワークにつないだマネージャーから SNMP で監視し、Syslog とトラップを受ける |
| サーバーの監視（Windows Server） | Windows Server のサービス・イベントログを監視する |
| ジョブ | cron で動いているバッチを、ジョブネットとカレンダーに移す |
| 移行の段取り | 設定の棚卸し・まとめての登録・受信サーバーの IP を引き継ぐ切り替えと切り戻し |

順番は[シリーズのページ](/series/#hinemos)で確かめられます。

## 構成

```mermaid
flowchart LR
  NET((インターネット)) --- R[ホームルーター]
  R --- V0
  PC["作業PC<br>Tera Term・ブラウザ"] --- R
  subgraph PVE[Proxmox ホスト]
    V0["vmbr0<br>（自宅の LAN 側。物理 NIC）"]
    HOST["ホストの OS<br>踏み台・NAT"]
    V30["vmbr30 172.30.0.1<br>（内部のブリッジ。物理 NIC 無し）"]
    V0 --- HOST --- V30
    V30 --- M["VM 931 hinemos-mgr<br>172.30.0.10<br>ゲートウェイ無し"]
    V30 --- S["VM 932 lab-srv1<br>172.30.0.21<br>ゲートウェイ無し"]
    V30 --- ML["VM 933 lab-mail<br>172.30.0.25<br>メールサーバー"]
    V30 --- D["VM 939 lab-dl<br>172.30.0.99<br>ゲートウェイ 172.30.0.1"]
  end
```

通信の通り道は、次の2つです。

| 通信 | 通り道 |
|---|---|
| 作業PC から VM への SSH・Web 画面 | 作業PC → ホームルーター → vmbr0 → **ホストの OS**（Tera Term 1 の SSH。ここで転送） → vmbr30 → VM |
| lab-dl からインターネット | lab-dl → vmbr30 → **ホストの OS**（NAT で送信元を Proxmox ホストの IP に変える） → vmbr0 → ホームルーター → インターネット |

hinemos-mgr と lab-srv1 にはゲートウェイ（外への出口）を設定していないので、vmbr30 の外には出られません。これで「インターネットに出られないサーバー」を作っています。

| VM | 役割 | インターネット |
|---|---|---|
| hinemos-mgr | Hinemos マネージャーと Web クライアント | 出られない |
| lab-srv1 | 監視される側のサーバー | 出られない |
| lab-mail | メールサーバー（本番の社内メールサーバーの代わり）。Hinemos からのメールを受け取り、`labadmin` のメールボックスに入れる | 出られる（作るときにメールサーバーのソフトを入れるため） |
| lab-dl | パッケージをそろえるダウンロード用の VM | 出られる |

4台とも Oracle Linux 9 です。Hinemos のマネージャーの対応 OS は、**RHEL（Red Hat Enterprise Linux）・Oracle Linux・Amazon Linux 2023** です（マニュアル 2.2.1.2）。このうち Oracle Linux は無償で使え、RHEL と互換なので、手順は RHEL 9 でもそのまま使えます。

## 環境の準備

### 準備1：NAT 用の内部ブリッジを作る（初回のみ）

固定IPの VM をつなぐ内部のネットワーク（`vmbr30`、172.30.0.0/24）を Proxmox ホストに作ります。シリーズのあいだ使い続けるので、各回の撤去では消しません。

**Proxmox の Shell**

```bash
# 作業用のフォルダを作って移動する
mkdir -p /root/labs/proxmox-nat && cd /root/labs/proxmox-nat
# 作るスクリプトを取ってくる
curl -fsSLO https://raw.githubusercontent.com/koikoi1998/koikoi-blog-20260723/main/envs/proxmox-nat/setup-nat-bridge.sh
# 元に戻すスクリプトを取ってくる
curl -fsSLO https://raw.githubusercontent.com/koikoi1998/koikoi-blog-20260723/main/envs/proxmox-nat/remove-nat-bridge.sh
# 今あるブリッジとアドレスを表示する（vmbr30 という名前と 172.30.0.0/24 が使われていないか）
ip -br addr show
# 先頭の変数を確認する（上で重なっていなければ、そのままでよい）
nano setup-nat-bridge.sh
# 実行する
bash setup-nat-bridge.sh
```

```
==> バックアップ: /etc/network/interfaces.bak-20261225-210000
==> 設定を反映
==> 確認
vmbr30           UP             172.30.0.1/24 fe80::xxxx:xxxx:xxxx:xxxx/64
-A POSTROUTING -s 172.30.0.0/24 -o vmbr0 -j MASQUERADE
net.ipv4.ip_forward = 1
```

同じ名前のブリッジや、重なるネットワークがすでにある場合、スクリプトは何も変更せずに「エラー」と表示して止まります。そのときは、先頭の変数を使われていない名前・ネットワークに変え、このハンズオンの `vars.sh` の `NAT_BRIDGE`・`NAT_GW` と各 VM の IP もそろえてください。

ホストのネットワーク設定（`/etc/network/interfaces`）を変更します。元に戻すときは `bash remove-nat-bridge.sh` を実行します（[envs/proxmox-nat](https://github.com/koikoi1998/koikoi-blog-20260723/tree/main/envs/proxmox-nat)）。

### 準備2：Oracle Linux 9 のテンプレートを作る（初回のみ）

**Proxmox の Shell**

```bash
# テンプレート用のフォルダに移動する
mkdir -p /root/labs/proxmox-template && cd /root/labs/proxmox-template
# Oracle Linux 9 のテンプレートを作るスクリプトを取ってくる
curl -fsSLO https://raw.githubusercontent.com/koikoi1998/koikoi-blog-20260723/main/envs/proxmox-template/create-template-ol9.sh
# 実行する（イメージの取得に数分かかる）
bash create-template-ol9.sh
```

```
...
/var/lib/vz/template/iso/OL9U8_x86_64-kvm-b293.qcow2: OK
==> VM を作成してイメージを取り込む
==> テンプレート化
完了: VMID 9010 (ol9-cloudinit)
      VMID NAME                 STATUS     MEM(MB)    BOOTDISK(GB) PID
      9010 ol9-cloudinit        stopped    1024              37.00 0
```

`: OK` は、ダウンロードしたイメージが公開されているハッシュ値と一致した（途中で壊れていない）という意味です。VMID 9000（Ubuntu）と同じく、このテンプレートも撤去の対象外です。

### 準備3：VM を4台作る

**Proxmox の Shell**

```bash
# このハンズオンのフォルダを作って移動する
mkdir -p /root/labs/202612-hinemos-manager && cd /root/labs/202612-hinemos-manager
# スクリプトをまとめて取ってくる
for f in vars.sh create.sh destroy.sh break.sh; do curl -fsSLO https://raw.githubusercontent.com/koikoi1998/koikoi-blog-20260723/main/envs/202612-hinemos-manager/$f; done
# CI_PASSWORD（コンソールログイン用）を変更する
nano vars.sh
# VM を作って起動する（マネージャーは途中で1回再起動するので、5分ほどかかる）
bash create.sh
```

```
ホスト用の鍵: 作成
VM 931 (hinemos-mgr): 作成
VM 932 (lab-srv1): 作成
VM 933 (lab-mail): 作成
VM 939 (lab-dl): 作成
VM 931: 起動
VM 932: 起動
VM 933: 起動
VM 939: 起動
172.30.0.99 に SSH できるのを待っています（最大5分）....... → OK
172.30.0.21 に SSH できるのを待っています（最大5分） → OK
172.30.0.25 に SSH できるのを待っています（最大5分）... → OK
172.30.0.10 に SSH できるのを待っています（最大5分）.......... → OK
マネージャーの SELinux: Disabled
メールサーバーの postfix: active
完了
```

マネージャーだけ、初回の起動時に **SELinux を無効にして再起動**するように設定しています。Hinemos のマネージャーと Web クライアントは、SELinux が無効のサーバーにしか入れられないためです（マニュアルの要件）。

lab-mail には、作るときにメールサーバーのソフト（postfix）を入れ、172.30.0.0/24 から届いた `@lab.example` あてのメールを受け取るように設定しています。本番では社内のメールサーバーが**すでにある**前提なので、ハンズオンの手順には含めず、環境を作るときに自動で用意しています。

### 準備4：Tera Term で接続する

今回は、**Proxmox ホストを踏み台**にします。ホストは vmbr30 に足を持っているので、ホストへの SSH の中にトンネルを通せば、作業PC から 172.30.0.x の VM に届きます。

1. Tera Term で「設定の読み込み」から `TERATERM_lab.ini` を読み込み、「設定」→「SSH転送」で次の4つを**追加**する（前回までの転送は残しておいてよい）

| ローカルのポート | リッスン | リモート側ホスト | ポート | 行き先 |
|---|---|---|---|---|
| 31022 | 127.0.0.1 | 172.30.0.10 | 22 | hinemos-mgr の SSH |
| 31080 | 127.0.0.1 | 172.30.0.10 | 80 | Hinemos の Web 画面 |
| 32022 | 127.0.0.1 | 172.30.0.21 | 22 | lab-srv1 の SSH |
| 39022 | 127.0.0.1 | 172.30.0.99 | 22 | lab-dl の SSH |

2. 「設定の保存」で `TERATERM_lab.ini` に上書き保存する
3. **Tera Term 1**：＜ProxmoxのIP＞ に、ユーザー `root`・Proxmox の root のパスワードで SSH 接続する（これが踏み台。開いたままにする）
4. **Tera Term 2〜4**：新しい Tera Term で `127.0.0.1` の `31022`（hinemos-mgr）・`32022`（lab-srv1）・`39022`（lab-dl）に接続する。ユーザー名は `labadmin`、鍵は `lab_ed25519`

> 以降、**Proxmox の Shell** と書いた手順は、Web 画面の「Shell」でも Tera Term 1 でも構いません。

## Step 1：インターネットに出られる VM で、パッケージをそろえる

### やること

マネージャーに入れるものを、lab-dl でそろえます。Hinemos 本体（GitHub で配布されている rpm）と、Hinemos が必要とする OS のパッケージ（Java など）です。lab-dl は hinemos-mgr と同じテンプレートから作ったので、入っているパッケージが同じです。

集めるパッケージと、マニュアルとの関係は次のとおりです。**マニュアルに無いものは、理由と、本番でも同じことをするかを書いています。**

| パッケージ | マニュアルでの扱い | 本番では |
|---|---|---|
| `java-1.8.0-openjdk` | 必須（2.2.1.3・2.2.2.3。Java の3つの選択肢から1つ） | 入れる |
| `vim-common`・`tar`・`unzip` | 必須（マネージャー：vim-common・tar、Web クライアント：tar・unzip） | 入れる |
| `google-noto-sans-cjk-ttc-fonts` | 必須（2.2.2.3 の ※2。RHEL・Oracle Linux 8 以降の日本語環境の Web クライアント） | 入れる |
| `net-snmp`・`net-snmp-utils` | セルフチェック機能を使うときは必須（表 2-2-1-4） | 入れる |
| `zip` | メンテナンススクリプトを使うときは必須（表 2-2-1-4） | 入れる |
| `wsmancli` | Windows サービス監視を使うときは必須（表 2-2-1-5） | Windows のサーバーを監視するなら入れる |
| `java-1.8.0-openjdk-devel`・`sysstat`・`lsof`・`tcpdump` | 推奨 | 入れる（障害のときの調査に使う） |
| `glibc-langpack-ja` | **マニュアルに無い**。マニュアルは「`LANG` が `ja_JP.UTF-8` であること」を求めていて（2.2.1.5・2.2.2.5）、そのための日本語の言語データ。**インストール先の glibc と同じ版を指定する**（下の「何が起きているか」） | OS を日本語でインストールしてあれば最初から入っている。最小構成や、今回のようなクラウド用のイメージは英語だけなので、入れる |
| `postfix`・`s-nail` | **集めない**。メールサーバーは別の VM（lab-mail）が受け持つ。Hinemos はメールサーバーにメールを渡すだけで、マネージャーにメールサーバーのソフトは要らない | 入れない。社内のメールサーバーを、Hinemos の設定（`mail.smtp.host`）で指定する |
| `firewalld` | **集めない**。OS の標準の機能で、テンプレートに最初から入っている（一覧に入れると、入っているものが新しい版に更新されてしまう） | 社内のルールに従う。マニュアル 2.2.9 のポートの一覧を元に、開けるポートを決める |
| `dnf-plugins-core`・`createrepo_c` | **マニュアルに無い**。集めて持ち込むための道具で、lab-dl にだけ入れる | インストール先が社内のリポジトリ（Red Hat Satellite やミラー）につながるなら不要 |

入れ方には、マニュアルに無い決まりを2つ足します。どちらも「**マニュアルの要件を満たしたうえで、入るものを必要な分だけにし、何度やっても同じ結果にする**」ためです。

| 決まり | 理由 |
|---|---|
| **弱い依存は入れない**（`--setopt=install_weak_deps=False`） | 弱い依存は「あると便利」という扱いのパッケージで、無くても動きます。入れると、Java が「あると便利」とする画面・音声まわりのソフト（`flatpak`・`pipewire` など）まで入り、数が倍ほどに増えます。マニュアルの必須・推奨にも含まれません |
| **すでに入っている OS のパッケージを更新しない** | Hinemos の導入と OS の更新を混ぜないためです。混ぜると、問題が起きたときに、どちらが原因かを切り分けにくくなります。OS の更新は、別の作業として計画して行います。そのため、日本語の言語パックは glibc と同じ版を指定し、Step 2 では一覧のうち**まだ入っていないものだけ**を入れます（マニュアルの必須の `tar` はテンプレートに古い版が入っていて、一覧をそのまま `dnf install` に渡すと新しい版に更新されるため。マニュアルが求めているのは「入っていること」で、版の指定はありません） |

**lab-dl**

```bash
# root になる
sudo -i
# インターネットに出られることを確かめる
curl -sI https://github.com | head -1
# 集める場所を作って移動する
mkdir -p /root/hinemos-offline && cd /root/hinemos-offline
# Hinemos のマネージャーを取ってくる（リリース番号2の最新版）
curl -fLO https://github.com/hinemos/hinemos/releases/download/v7.2.0_2/hinemos-7.2-manager-7.2.0-2.el9.x86_64.rpm
# Hinemos の Web クライアントを取ってくる（リリース番号2では更新されていないので、最初の 7.2.0 のもの）
curl -fLO https://github.com/hinemos/hinemos/releases/download/v7.2.0/hinemos-7.2-web-7.2.0-1.el9.x86_64.rpm
# この VM の glibc の版を調べる（hinemos-mgr と同じテンプレートなので、同じ版のはず）
GLIBC_VER=$(rpm -q --qf '%{VERSION}-%{RELEASE}' glibc); echo $GLIBC_VER
# 集めるパッケージの一覧（マニュアルの必須・推奨と、上の表で足すもの。日本語の言語パックは glibc と同じ版）
PKGS="java-1.8.0-openjdk java-1.8.0-openjdk-devel vim-common tar unzip zip net-snmp net-snmp-utils sysstat lsof tcpdump wsmancli google-noto-sans-cjk-ttc-fonts glibc-langpack-ja-$GLIBC_VER"
# ① この VM に入れるとしたら必要になるものを、入れずにダウンロードだけする（弱い依存は除く）
dnf -y install --downloadonly --downloaddir=. --setopt=install_weak_deps=False $PKGS
# パッケージを集める道具（dnf download）と、リポジトリの目次を作る道具を入れる
dnf -y install dnf-plugins-core createrepo_c
# ② 依存するものを、この VM に入っているかどうかに関係なく「すべて」集める（保険）
dnf download --resolve --alldeps --arch x86_64 --arch noarch --destdir . $PKGS
# 集めた rpm から、リポジトリの目次（repodata）を作る
createrepo_c .
# 持ち込んだ先で照合するため、全ファイルのハッシュ値を記録する
find . -type f ! -name SHA256SUMS -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS
# 集めた数と大きさを確かめる
ls *.rpm | wc -l; du -sh .
```

集めたフォルダを、Proxmox ホストを経由してマネージャーに運びます。

**Proxmox の Shell**

```bash
# ① lab-dl から、フォルダを1つのファイル（tar）にして持ち出す
ssh -i /root/.ssh/lab_hinemos -o StrictHostKeyChecking=accept-new labadmin@172.30.0.99 'sudo tar -C /root -cf - hinemos-offline' > /root/hinemos-offline.tar
# ② 大きさを確かめる
ls -lh /root/hinemos-offline.tar
# ③ hinemos-mgr の /root に展開する
ssh -i /root/.ssh/lab_hinemos -o StrictHostKeyChecking=accept-new labadmin@172.30.0.10 'sudo tar -C /root -xf -' < /root/hinemos-offline.tar
```

### 期待される結果

```
HTTP/2 200
...
2.34-272.0.1.el9_8
...
424
662M	.
```

1行目の glibc の版は、テンプレートの版によって変わります（Step 2 で、hinemos-mgr と同じかを確かめます）。rpm の数と大きさは、その時点のパッケージの版によって少し変わります。ホストに `hinemos-offline.tar`（約670MB）ができ、マネージャーに展開されれば完了です。

### 何が起きているか

- **集めたフォルダは「持ち運べるリポジトリ」です。** `createrepo_c` で目次（`repodata`）を作っておくと、持ち込んだ先で `dnf` が普段のリポジトリと同じように扱い、**必要なものだけを選んで入れて**くれます。rpm を1つずつ `rpm -ivh` する必要はありません。
- **集め方を2つ重ねているのは、どちらか1つだと漏れが出ることがあるためです。**

| 集め方 | 集まるもの | これだけだと漏れるもの |
|---|---|---|
| ① `dnf install --downloadonly` | この VM に実際に入れるときに必要なもの | この VM にすでに入っている部品（インストール先に無ければ足りなくなる） |
| ② `dnf download --resolve --alldeps` | 依存するものすべて（この VM に入っているかどうかに関係なく） | — |

  ①は「同じテンプレートから作った VM なら、インストール先と同じ結果になる」ことを使っています。②は、ダウンロード用の VM とインストール先が少し違っても足りるようにするための保険です。フォルダには使わないものも入りますが、インストールするときに `dnf` が必要なものだけを選びます。
- **日本語の言語パックは、glibc（OS の基本の部品）と同じ版を指定します。** glibc と言語パック（英語の `glibc-langpack-en` も）は、**必ず同じ版にそろえる**決まりがあります。版を指定しないと最新の言語パックが選ばれ、それに合わせて glibc と英語の言語パックまで更新が必要になります（このハンズオンを作るときに、それで `cannot install both glibc-…` というエラーになりました）。Oracle Linux・RHEL のリポジトリには古い版も残っているので、インストール先と同じ版を選べます。
- **再現性は「集めたフォルダ」で担保します。** リポジトリの中身は日々新しくなるので、同じコマンドでも、後日実行すると違う版が集まります。本番では、検証で使ったフォルダ（と `SHA256SUMS`）をそのまま保管し、本番にも同じものを持ち込みます。
- 現場では、この tar ファイルを USB メモリや、ファイルの受け渡し用のサーバーで運びます。**運ぶ前と後でハッシュ値を照合**するのは、途中で壊れていないことと、すり替わっていないことを確かめるためです。
- ダウンロード用の VM は、**インストール先と同じ OS・同じメジャーバージョン（今回は Oracle Linux 9）**にします。版が違うと、集めたパッケージが入らないことがあります。

## Step 2：マネージャーをオフラインで入れる

### やること

ブロックごとに、すぐ下に**結果の例**を載せています。1つ実行したら、結果を見比べてから次へ進みます。

**① 閉じた環境になっていることを確かめる（hinemos-mgr）**

```bash
# root になる
sudo -i
# インターネットに出られないことを確かめる（失敗するのが正しい）
curl -sS -m 5 -I https://github.com
# 外への経路（default）が無いことを確かめる
ip route
# SELinux が無効になっているか
getenforce
```

結果の例：

```
curl: (6) Could not resolve host: github.com
172.30.0.0/24 dev eth0 proto kernel scope link src 172.30.0.10 metric 100
Disabled
```

（`curl` は `(28)` のタイムアウトになることもあります。どちらも「外に出られない」という意味です。インターフェースの名前は `ens18` などになることもあります）

**② 持ち込んだものを確かめ、dnf を持ち込んだリポジトリに向ける（hinemos-mgr）**

```bash
# 持ち込んだファイルが壊れていないか（何も表示されず OK が出れば一致）
cd /root/hinemos-offline && sha256sum --quiet -c SHA256SUMS && echo OK
# この VM の glibc の版を調べ、持ち込んだ日本語の言語パックと同じ版があるか確かめる
GLIBC_VER=$(rpm -q --qf '%{VERSION}-%{RELEASE}' glibc); ls glibc-langpack-ja-$GLIBC_VER.*
# 前に読んだリポジトリの目次が残っていれば捨てる（持ち込み直したときに、古い目次が使われないように）
dnf clean all
# 以降の dnf を、持ち込んだリポジトリだけに向け、毎回目次を読み直す（長いので変数にする。-y は付けず、入るものを見てから y を押す）
DNF="dnf --disablerepo=* --repofrompath=offline,file:///root/hinemos-offline --setopt=offline.gpgcheck=0 --setopt=offline.metadata_expire=0"
```

結果の例：

```
OK
glibc-langpack-ja-2.34-272.0.1.el9_8.x86_64.rpm
0 files removed
```

**③ Hinemos が必要とするパッケージを入れる（hinemos-mgr）**

```bash
# Step 1 と同じ一覧
PKGS="java-1.8.0-openjdk java-1.8.0-openjdk-devel vim-common tar unzip zip net-snmp net-snmp-utils sysstat lsof tcpdump wsmancli google-noto-sans-cjk-ttc-fonts glibc-langpack-ja-$GLIBC_VER"
# 一覧のうち、まだ入っていないものだけを選ぶ（すでに入っているもの＝tar などは、更新しないように外す）
NEED=$(for p in $PKGS; do rpm -q $p >/dev/null || echo $p; done); echo $NEED
# 選んだものを入れる（弱い依存は入れない。Upgrading の欄が無いことを確かめてから y）
$DNF --setopt=install_weak_deps=False install $NEED
```

結果の例：`echo $NEED` に `tar` が出ません（テンプレートに最初から入っているため）。`y` を押す前に、一覧の最後の `Transaction Summary` を確かめます。**`Install` だけで、`Upgrade` の行が無い**ことが、OS のパッケージを更新していない証拠です。

```
java-1.8.0-openjdk java-1.8.0-openjdk-devel vim-common unzip zip net-snmp net-snmp-utils sysstat lsof tcpdump wsmancli google-noto-sans-cjk-ttc-fonts glibc-langpack-ja-2.34-272.0.1.el9_8
...
Transaction Summary
=============================================================================
Install  1xx Packages

Total size: 1xx M
Is this ok [y/N]:
```

数は 100 個台になります（マニュアルの必須の `java-1.8.0-openjdk` が、画面まわりの部品を多く必要とするため）。最後に `完了しました!`（英語のままなら `Complete!`）と出れば成功です。

<details>
<summary>パッケージが入らない・Upgrade の行が出る場合</summary>

| 出力 | 原因 | 対応 |
|---|---|---|
| `ls glibc-langpack-ja-…` が「そのようなファイルはありません」 | lab-dl と hinemos-mgr の glibc の版が違う（どちらかで OS を更新した） | lab-dl の `GLIBC_VER` を hinemos-mgr の値にして、Step 1 をやり直す |
| `cannot install both glibc-…` | 版を指定せずに日本語の言語パックを入れようとした（最新の言語パックが、最新の glibc を必要とする） | 一覧の `glibc-langpack-ja-$GLIBC_VER` を確かめる |
| 持ち込み直したのに、前と同じエラー | dnf が、前に読んだ古い目次を使っている。`Last metadata expiration check: 1:00:34 ago` のように、少し前の時刻が出ているのが目印 | `dnf clean all` で捨ててから、やり直す |
| `Upgrade` の行がある | `$NEED` ではなく一覧をそのまま渡した（すでに入っている `tar` が新しい版に更新される）、または新しく入れるものが、入っている部品の新しい版を必要としている | `N` で止め、`echo $NEED` を確かめる。それでも出るなら、何が何を必要としているかを `$DNF repoquery --whatrequires <更新される名前>` で調べる |

エラーで `--allowerasing` を勧められても、付けてはいけません。入っているパッケージを**消して**進めてしまいます。

</details>

**④ OS の言語を日本語にする（hinemos-mgr）**

```bash
# OS の言語を日本語にする（Hinemos はインストール時の言語の設定を引き継ぐ）
localectl set-locale LANG=ja_JP.UTF-8
# 設定されたことを確かめる
localectl status
# 今のシェルにも反映する
export LANG=ja_JP.UTF-8
```

結果の例：

```
System Locale: LANG=ja_JP.UTF-8
    VC Keymap: us
   X11 Layout: us
```

**⑤ Hinemos を入れて起動する（hinemos-mgr）**

```bash
# Hinemos のマネージャーと Web クライアントを入れる（2つだけが Install に出ることを確かめてから y）
$DNF --setopt=install_weak_deps=False install hinemos-7.2-manager hinemos-7.2-web
# マネージャーの言語が日本語になったか（マニュアル 2.3.1 の手順4）
grep "export LANG" /opt/hinemos/etc/hinemos.cfg
# マネージャーと Web クライアントを起動する（マネージャーは起動に1〜2分かかる）
systemctl start hinemos_manager hinemos_web
```

結果の例（インストールの最後と、`grep` の結果）：

```
Created symlink /etc/systemd/system/multi-user.target.wants/hinemos_web.service → /usr/lib/systemd/system/hinemos_web.service.
Created symlink /etc/systemd/system/multi-user.target.wants/hinemos_manager.service → /usr/lib/systemd/system/hinemos_manager.service.
Created symlink /etc/systemd/system/multi-user.target.wants/hinemos_pg.service → /usr/lib/systemd/system/hinemos_pg.service.
...
インストール済み:
  hinemos-7.2-manager-7.2.0-2.el9.x86_64  hinemos-7.2-web-7.2.0-1.el9.x86_64
完了しました!
export LANG=ja_JP.UTF-8
```

**⑥ 動いているものを確かめる（hinemos-mgr）**

1〜2分待ってから実行します。

```bash
# Hinemos の3つのサービスの状態を表示する
systemctl is-active hinemos_pg hinemos_manager hinemos_web
# Hinemos が待ち受けているポートを表示する（待ち受けているだけで、ファイアウォールの穴はまだ開いていない）
ss -ltnup | grep -E 'java|postgres|snmpd'
# ファイアウォール（firewalld）が動いていて、自動起動になっていることを確かめる（テンプレートでは最初から有効）
systemctl enable --now firewalld
# 今、ファイアウォールで開いているポートを表示する（まだ何も無い）
firewall-cmd --list-ports
```

結果の例：

```
active
active
active
udp   UNCONN 0      0         0.0.0.0:161      0.0.0.0:*    users:(("snmpd",...))
udp   UNCONN 0      0               *:162            *:*    users:(("java",...))
udp   UNCONN 0      0               *:514            *:*    users:(("java",...))
tcp   LISTEN 0      1644      0.0.0.0:24001    0.0.0.0:*    users:(("postgres",...))
tcp   LISTEN 0      50              *:514            *:*    users:(("java",...))
tcp   LISTEN 0      100             *:80             *:*    users:(("java",...))
tcp   LISTEN 0      4096            *:8083           *:*    users:(("java",...))
tcp   LISTEN 0      50              *:8082           *:*    users:(("java",...))
tcp   LISTEN 0      50              *:8081           *:*    users:(("java",...))
tcp   LISTEN 0      4096            *:8080           *:*    users:(("java",...))
...

```

`firewall-cmd --list-ports` は空の行になります。`ss` で見えるのは「Hinemos がその番号で待っている」ことで、外から届くかはファイアウォールで決まります。

**⑦ ファイアウォールを開ける（hinemos-mgr）**

**ここからは自分で組み立てます。** 外から受ける必要がある通信だけを、firewalld で開けてください。今回の範囲で必要なのは次の3つです。どの番号が何に使われるかは、このステップの最後の「Hinemos の通信の全体像」の表にあります。

- 作業PC のブラウザから、Web 画面（Web クライアント）に入る（今回は HTTP で入る）
- ネットワーク機器やサーバーから、Syslog（TCP と UDP の両方）を受ける
- ネットワーク機器から、SNMP トラップを受ける

<details>
<summary>ヒント</summary>

- ポートの番号は、⑥の `ss` の結果と、「Hinemos の通信の全体像」の表にあります。
- `firewall-cmd --permanent --add-port=番号/tcp` で追加し、`firewall-cmd --reload` で反映します。`firewall-cmd --list-ports` で確かめます。

</details>

<details>
<summary>答えを見る（自分で書いてから開く）</summary>

**hinemos-mgr**

```bash
# Web 画面（Web クライアント）
firewall-cmd --permanent --add-port=80/tcp
# Syslog（TCP）
firewall-cmd --permanent --add-port=514/tcp
# Syslog（UDP）
firewall-cmd --permanent --add-port=514/udp
# SNMP トラップ
firewall-cmd --permanent --add-port=162/udp
# 反映する
firewall-cmd --reload
# 開いているポートを表示する
firewall-cmd --list-ports
```

```
80/tcp 514/tcp 162/udp 514/udp
```

- 443（HTTPS）は、Web 画面を HTTPS にする設定をしたときだけ使います。今回は HTTP なので開けません。
- 8080（マネージャーの入り口）は、Web クライアントが同じサーバーから使うだけなので開けません。エージェントを入れる次回に、8083 を足します。
- メールサーバーへの 25 番は、マネージャーから**出ていく**通信です。firewalld は初期設定で出ていく通信を止めないので、マネージャー側で開ける必要はありません（受ける側の lab-mail で開けてあります）。

</details>

### 期待される結果

- `systemctl is-active hinemos_pg hinemos_manager hinemos_web` が3つとも `active`
- `firewall-cmd --list-ports` に `80/tcp 514/tcp 162/udp 514/udp`（順番は違ってもよい）
- ③で `Upgrade` の行が出なかった（OS にもともと入っていたパッケージの版が変わっていない）

### 何が起きているか

Hinemos は、3つのサービスでできています。

| サービス | 中身 | 主なポート |
|---|---|---|
| `hinemos_pg` | 内部の DB（PostgreSQL）。ノード・監視の設定・監視の結果をすべてここに保存する | 24001/tcp |
| `hinemos_manager` | マネージャー本体（Java）。監視の実行・通知・ジョブの実行など、仕事は全部ここ | 8080/tcp（画面とつなぐ口）、8083/tcp（エージェント）、514（Syslog）、162/udp（SNMP トラップ） |
| `hinemos_web` | Web クライアント（Java）。ブラウザに画面を出し、裏でマネージャーの 8080 に話しかける | 80/tcp |

- **マニュアルは `rpm -ivh` で入れていますが、ここでは `dnf install` を使っています。** どちらも同じ rpm を入れ、rpm の中のインストーラーも同じように動きます。違いは、足りない部品があったときです。`rpm` は「この部品が無い」と表示して止まるだけですが、`dnf` はリポジトリから足りない部品を探して一緒に入れます。③で必要なパッケージを入れ終わっているので、⑤を `rpm -ivh hinemos-7.2-manager-*.rpm hinemos-7.2-web-*.rpm` にしても、同じ結果になります。インターネットに出られるサーバーでも同じで、必要なパッケージを先に入れておけば、マニュアルどおり `rpm -ivh` で入れられます。インストーラー（rpm の中のスクリプト）は最初に SELinux を確かめ、無効でなければ「Please disable SELinux.」と表示して止まります。
- **Hinemos の言語は、インストールしたときのシェルの `LANG` で決まります。** `localectl` だけでは今のシェルに反映されないので、`export LANG=ja_JP.UTF-8` も実行しています。英語で入ってしまったときは、マニュアルの「Hinemosマネージャのロケールと文字コードを変更する」で直します。
- **`localectl`・`firewalld` の操作は、マニュアルには書かれていない OS 側の作業です。** マニュアルが求めているのは「`LANG` が `ja_JP.UTF-8` であること」「必要なポートで通信できること」までで、その実現方法は OS の手順になります。
- **Web クライアントは「画面の係」で、監視そのものはしていません。** Web クライアントを止めても、マネージャーは監視とメールを続けます（Step 6 で体験します）。
- **ファイアウォールは、外から受ける必要がある口だけを開けます。** 24001（DB）は全部の待ち受け（`0.0.0.0`）になっていますが、外から触らせる理由はありません。開けたままにすると、DB に直接つながれる危険があります。
- **入るパッケージの数は 100 個台です。** 一覧に書いたのは 14 個（テンプレートに入っている `tar` を除くと 13 個）ですが、マニュアルの必須の `java-1.8.0-openjdk` が、画面の表示に使う部品（`gtk3`・`libX11` など）を多く必要とします。Hinemos のマネージャーは画面の無いサーバーでも動きますが、マニュアルが `java-1.8.0-openjdk` を指定しているので、それに従います。画面まわりを省いた `java-1.8.0-openjdk-headless` もありますが、マニュアルの対象外なので使いません。
- **弱い依存を入れないと、数はおよそ半分になります。** 付けずに入れると、Java が「あると便利」とする `flatpak`・`pipewire`（音声）・`tracker`（ファイル検索）なども入り、200 個を超えます。どれも Hinemos には関係なく、入れておくと更新の手間と、攻撃される入口が増えます。
- `snmpd` は、マネージャー自身の状態を確かめる「セルフチェック」のために、インストーラーが設定して起動します。

#### Hinemos の通信の全体像（マニュアル 2.2.9）

ファイアウォール（サーバーの OS とネットワーク機器の両方）の設計の元になる表です。**どちらからどちらへ**つなぐかで、開ける場所が変わります。

```mermaid
flowchart LR
  T["接続端末<br>（ブラウザ）"] -- "TCP 80 / 443" --> W["Web クライアント"]
  W -- "TCP 8080 / 8443" --> MG["マネージャー"]
  N["管理対象ノード<br>（サーバー・ネットワーク機器）"] -- "エージェント TCP 8083 / 8445<br>Syslog TCP・UDP 514<br>SNMP トラップ UDP 162" --> MG
  MG -- "エージェント UDP 24005<br>SNMP UDP 161<br>Ping（ICMP）<br>WinRM TCP 5985 / 5986" --> N
```

| 向き | 接続元 → 接続先 | ポート | 何に使うか | このハンズオン |
|---|---|---|---|---|
| マネージャーへ | 接続端末 → Web クライアント | TCP 80（HTTP）・443（HTTPS） | Web 画面 | 80 を開ける（今回） |
| マネージャーへ | Web クライアント・リッチクライアント → マネージャー | TCP 8080（HTTP）・8443（HTTPS） | 画面からの操作 | 同じサーバーなので開けない |
| マネージャーへ | エージェント → マネージャー | TCP 8083（HTTP）・8445（HTTPS） | エージェントの通信 | 次回（サーバーの監視）で開ける |
| マネージャーへ | 機器・サーバー → マネージャー | TCP・UDP 514 | Syslog | 開ける（今回）。使うのは「ネットワーク機器と Syslog」の回 |
| マネージャーへ | 機器 → マネージャー | UDP 162 | SNMP トラップ | 開ける（今回）。使うのは同上 |
| マネージャーへ | 機器・サーバー → マネージャー | TCP 8082 | カスタムトラップ監視（JSON） | 使わない |
| マネージャーから | マネージャー → エージェント | UDP 24005 | エージェントへの合図 | 次回。**監視される側**のファイアウォールで開ける |
| マネージャーから | マネージャー → 機器・サーバー | UDP 161 | SNMP でのリソース監視 | 「ネットワーク機器と Syslog」の回 |
| マネージャーから | マネージャー → 機器・サーバー | ICMP | Ping 監視 | Step 4 で使う（相手が ping に返事をする必要がある） |
| マネージャーから | マネージャー → Windows | TCP 5985・5986（WinRM） | Windows サービス監視 | 次回 |
| マネージャーから | マネージャー → メールサーバー | TCP 25（`mail.smtp.port` で変更できる） | メール通知。**2.2.9 の表には無い**が、4.4.8.3.2 の設定のとおり必要 | Step 4 で使う（lab-mail の 25 番） |
| マネージャーの中だけ | — | TCP 24001（DB）・7100 / 7101（JMX）、UDP 161（セルフチェック） | 内部の通信 | 開けない |

- 「マネージャーから」の通信は、**監視される側**（サーバーのファイアウォール・途中のネットワーク機器）で受け入れる設定が要ります。マネージャーのファイアウォールだけ開けても、監視はできません。
- 途中にファイアウォールや負荷分散装置がある場合、**Syslog の TCP 514 は「無通信タイムアウト」を無効にする**よう、マニュアル（2.2.9.6）に書かれています。つなぎっぱなしの接続が途中で切られると、ログが失われるためです。
- 実際にポートを開けて、周りのサーバーや機器と通信させるのは、次回以降の回で行います。

> **2026年12月16日に、Hinemos 7.2.0 の脆弱性の修正が公開されています**（エージェントとの通信の認証）。配布されているのはソースコードと、マネージャーを作り直す手順だけです。今回のラボは外とつながらない閉じた環境なので、配布されている 7.2.0 のまま進めます。実際に運用するサーバーでは、[公式のお知らせ](https://www.hinemos.info/hinemos-vulnerability-20261216)を確認して修正を当ててください。

## Step 3：Web 画面にログインし、初期パスワードを変える

### やること

1. 作業PC のブラウザで `http://127.0.0.1:31080/` を開く（Tera Term 1 の転送を通って、hinemos-mgr の 80 番に届く）
2. ログインの画面で、次を入力して「ログイン」

| 項目 | 値 |
|---|---|
| ユーザID | `hinemos` |
| パスワード | `hinemos` |
| 接続先URL | `http://localhost:8080/HinemosWeb/` |

3. メニューの「パースペクティブ」→「パースペクティブ表示」→「アカウント」を開く
4. 「アカウント[ユーザ]」で `hinemos` を選び、「パスワード変更」で新しいパスワードにする
5. 一度ログアウトし、新しいパスワードでログインし直す
6. 「パースペクティブ表示」で、**リポジトリ**・**監視設定**・**監視履歴**を順に開き、どんな画面があるかを見ておく

### 期待される結果

- ログイン後に「スタートアップ」の画面が表示される
- 新しいパスワードでログインし直せる（古いパスワードでは入れない）

### 何が起きているか

- **接続先URL は、ブラウザから見た住所ではなく、Web クライアントから見たマネージャーの住所です。** Web クライアントとマネージャーが同じサーバーにいるので `localhost` になります。ブラウザで開いている `127.0.0.1:31080` とは別物です。2台に分けて構築する場合は、ここにマネージャーの IP を書きます。
- **初期のユーザーとパスワード（`hinemos` / `hinemos`）は、マニュアルにも載っている公開の値です。** 構築したらすぐ変えるのが基本です。
- Hinemos の画面は「パースペクティブ」（作業ごとの画面のまとまり）でできています。今回使うのは次の3つです。

| パースペクティブ | 何をする所か |
|---|---|
| リポジトリ | 監視する相手（ノード）と、ノードのグループ（スコープ）を登録する |
| 監視設定 | 監視の設定と、通知の設定（誰に・どう知らせるか）を作る |
| 監視履歴 | 監視の結果（今の状態＝ステータス、起きたこと＝イベント）を見る |

## Step 4：ノードを登録し、Ping 監視とメール通知を作る

### やること

Hinemos の基本の流れは、**ノードを登録する → 通知を作る → 監視を作る（どのノードを・どう見て・どの通知で知らせるか）→ 監視履歴で見る**、です。lab-srv1 を Ping で監視し、止まったらメールが届くようにします。

**① メールサーバーに送れるようにする**

Hinemos は、メールを自分では配らず、**Hinemos プロパティ `mail.smtp.host` に書いたメールサーバー**に渡します（マニュアル 4.4.8.3.2）。初期値は `127.0.0.1`（マネージャー自身）なので、そのままではメールが送れません。lab-mail（172.30.0.25）に変えます。

まず、マネージャーからメールサーバーの 25 番に届くかを、Hinemos の外で確かめます。

**hinemos-mgr**

```bash
# 試しのメールの中身を作る
printf 'From: admin@hinemos.com\nTo: labadmin@lab.example\nSubject: smtp test from hinemos-mgr\n\nhello\n' > /tmp/testmail.txt
# メールサーバー（lab-mail の 25 番）に、labadmin@lab.example あてで送る
curl -sS smtp://172.30.0.25:25 --mail-from admin@hinemos.com --mail-rcpt labadmin@lab.example -T /tmp/testmail.txt && echo 送信OK
```

届いたかを、lab-mail で確かめます。

**Proxmox の Shell**

```bash
# lab-mail の labadmin のメールボックスの、件名の一覧を表示する
ssh -i /root/.ssh/lab_hinemos -o StrictHostKeyChecking=accept-new labadmin@172.30.0.25 'mail -H'
```

届いていたら、Hinemos の設定を変えます（Web 画面）。

1. 「パースペクティブ表示」→「メンテナンス」を開き、「メンテナンス[Hinemosプロパティ]」を表示する
2. `mail.smtp.host` を選んで「変更」し、値を `172.30.0.25` にして「OK」

**② ノードを登録する（Web 画面）**

1. 「リポジトリ」パースペクティブの「リポジトリ[ノード]」で「作成」
2. 次を入力して「登録」

| 項目 | 値 |
|---|---|
| ファシリティID | `lab-srv1` |
| ファシリティ名 | `lab-srv1` |
| プラットフォーム | `Linux` |
| IPアドレスのバージョン | `4` |
| IPv4のアドレス | `172.30.0.21` |
| ノード名 | `lab-srv1` |

**③ 通知を2つ作る（Web 画面）**

「監視設定」パースペクティブの「監視設定[通知]」で「作成」し、次の2つを作ります。

通知種別を選んで「次へ」を押すと、設定の画面が開きます。桃色の欄は入力が必須です。書いていない項目は初期値のまま（空欄のまま）にします。

| 項目 | イベント通知 | メール通知 |
|---|---|---|
| 通知ID（必須） | `EVENT-ALL` | `MAIL-ADMIN` |
| 説明 | `すべての重要度をイベントに残す` | `管理者にメールで知らせる` |
| 重要度変化後の初回通知：同じ重要度の監視結果が「〇」回以上連続した場合に初めて通知する（必須） | `1` | `1` |
| 重要度変化後の二回目以降の通知 | 常に通知する（初期値） | **通知しない** |
| 重要度ごとの通知 | 情報・警告・危険・不明をすべてチェック（状態は初期値の「未確認」） | 情報・警告・危険・不明をすべてチェックし、メールアドレスに4つとも `labadmin@lab.example` |
| メールテンプレートID | ― | 空欄（初期のテンプレートを使う） |

「〇回以上連続した場合に初めて通知する」は、**同じ結果が何回続いたら通知するか**です。`1` なら、状態が変わった1回目ですぐ通知します。`3` にすると、3回続けて同じ結果になるまで待ってから1回通知します（通知が3回届くのではありません）。一瞬だけの失敗で通知しないようにしたいときに増やします。

**④ Ping 監視を作る（Web 画面）**

1. 「監視設定[一覧]」で「作成」し、監視の種類で「PING監視（数値）」を選ぶ
2. 次を入力して「登録」（書いていない項目は初期値のまま）

| 項目 | 値 |
|---|---|
| 監視項目ID（必須） | `PING-SRV1` |
| 説明 | `lab-srv1 の死活監視` |
| スコープ（必須） | 「参照」で `lab-srv1` を選ぶ |
| 条件：間隔 | `1分`（初期値は5分） |
| チェック設定・判定 | 初期値のまま（実行回数 1回、間隔 1000ミリ秒、タイムアウト 5000ミリ秒） |
| 通知ID | 「選択」で `EVENT-ALL` と `MAIL-ADMIN` |
| アプリケーション（必須） | `PING` |
| 収集 | チェックしない |

「アプリケーション」は、イベントとステータスの「アプリケーション」欄に出る分類の名前です。何の監視から来た通知かが一目で分かるように、監視の種類で付けます（`PING-SRV1` のように監視項目IDと同じにしても動きます）。

**⑤ 止めて、通知を確かめる**

1. 「監視履歴」パースペクティブを開き、1〜2分待って、「監視履歴[ステータス]」に lab-srv1 が「情報」で出ることを確かめる
2. Proxmox の Shell で lab-srv1 を止める

**Proxmox の Shell**

```bash
# lab-srv1 をシャットダウンする
qm shutdown 932
```

3. 2分ほど待ち、「監視履歴[イベント]」と lab-mail のメールを確かめる

**Proxmox の Shell**

```bash
# lab-mail の labadmin のメールボックスの、件名の一覧を表示する
ssh -i /root/.ssh/lab_hinemos -o StrictHostKeyChecking=accept-new labadmin@172.30.0.25 'mail -H'
```

4. lab-srv1 を起動し、2分ほど待って、もう一度イベントとメールを確かめる

**Proxmox の Shell**

```bash
# lab-srv1 を起動する
qm start 932
```

### 期待される結果

① の試しのメールは、`送信OK` と表示され、lab-mail の一覧に出ます（日時の表示は環境によって少し違います）。

```
送信OK
```

```
>N  1 admin@hinemos.com     Fri Dec 25 21:30  14/447   "smtp test from hinemos-mgr"
```

⑤ では、次の順に変わります。

| 時点 | 監視履歴[ステータス] | 監視履歴[イベント] | メール |
|---|---|---|---|
| 監視を作った直後 | lab-srv1：情報 | 「情報」のイベントが1件 | 「情報」のメールが1通 |
| lab-srv1 を止めて1〜2分後 | lab-srv1：危険 | 「危険」のイベントが増える | 「危険」のメールが1通 |
| 止めたまま、さらに数分 | 危険のまま | 「危険」のイベントは増えない | 増えない |
| lab-srv1 を起動して1〜2分後 | lab-srv1：情報 | 「情報」のイベントが増える | 「情報」（復旧）のメールが1通 |

メールの一覧は、例えば次のようになります（件名の書き方は、Hinemos の初期のテンプレートで決まります。日時の表示は環境によって違います）。

```
 N  2 Hinemos Admin         2026-12-30 04:38   26/1067  "Hinemos通知(情報)"
 N  3 Hinemos Admin         2026-12-30 04:45   26/1070  "Hinemos通知(危険)"
 N  4 Hinemos Admin         2026-12-30 04:49   26/1067  "Hinemos通知(情報)"
```

### 何が起きているか

- **ステータスは「今の状態」、イベントは「起きたことの記録」です。** ステータスはノードと監視の組み合わせごとに1行で、上書きされていきます。イベントは、通知のたびに1件ずつ積み上がります。障害の対応では、イベントを見て「いつから・何が」を確かめ、ステータスで「今も続いているか」を確かめます。
- **通知は、監視とは別の設定です。** 1つの通知（例えば `MAIL-ADMIN`）を、たくさんの監視で使い回します。宛先を変えるときは、通知を1か所直すだけで済みます。
- **「二回目以降の通知」を「通知しない」にしたので、状態が変わったときだけメールが来ます。** 初期値の「常に通知する」のままだと、止まっている間、1分ごとに「危険」のメールが届き続けます。監視する台数が多い環境で、障害のたびにメールが何十通も届くと、本当に大事な通知が埋もれます。
- PING 監視は、マネージャーから相手に ping を打ち、返事が無い・遅い・欠けるのを数値で判定します。判定の初期値は、応答時間が 1000 ミリ秒・欠け（パケット紛失）が 1% までなら「情報」、3000 ミリ秒・51% までなら「警告」、それを超えると「危険」です。

## Step 5：スコープでまとめて監視する

### やること

**ここからは自分で組み立てます。** 次のようにしてください。

1. Proxmox ホストの内部ブリッジ側（`172.30.0.1`）を、ノード `lab-gw` として登録する（プラットフォームは `Linux`）
2. スコープ `LAB-SERVERS` を作り、`lab-srv1` と `lab-gw` を割り当てる
3. `LAB-SERVERS` を対象にした PING 監視 `PING-LAB` を、**実行間隔 30秒**で作る（通知は Step 4 と同じ2つ）
4. 同じ相手に2つの監視が重ならないように、`PING-SRV1` を無効にする
5. 監視履歴[ステータス]で、2台とも `PING-LAB` で「情報」になっていることを確かめる

<details>
<summary>ヒント</summary>

- スコープは「リポジトリ[スコープ]」で、親にするスコープ（一番上）を選んでから「作成」します。ノードの割り当ては、スコープを選んで「割当て」です。
- 監視の対象（スコープ）には、ノード1台だけでなく、スコープを選べます。
- 監視の有効・無効は、「監視設定[一覧]」で監視を選んで切り替えます。

</details>

<details>
<summary>答えを見る（自分で書いてから開く）</summary>

1. 「リポジトリ[ノード]」→「作成」：ファシリティID `lab-gw`、ファシリティ名 `lab-gw`、プラットフォーム `Linux`、IPv4のアドレス `172.30.0.1`、ノード名 `lab-gw` →「登録」
2. 「リポジトリ[スコープ]」で一番上のスコープを選んで「作成」：ファシリティID `LAB-SERVERS`、ファシリティ名 `LAB-SERVERS` →「登録」。作った `LAB-SERVERS` を選んで「割当て」→ Ctrl キーを押しながら `lab-srv1` と `lab-gw` を選んで「割当て」
3. 「監視設定[一覧]」→「作成」→「PING監視（数値）」：監視項目ID `PING-LAB`、スコープ `LAB-SERVERS`、間隔 `30秒`、通知ID `EVENT-ALL` と `MAIL-ADMIN`、アプリケーション `PING` →「登録」
4. 「監視設定[一覧]」で `PING-SRV1` を選び、「無効」にする

監視履歴[ステータス]には、`PING-LAB` の行が2つ（lab-srv1 と lab-gw）出ます。

</details>

### 期待される結果

監視履歴[ステータス]に、`PING-LAB` で lab-srv1 と lab-gw の2行が「情報」で出ます。`PING-SRV1` の行は、無効にした後は更新されなくなります。

### 何が起きているか

- **スコープは、ノードのグループです。** 監視をスコープに対して作ると、スコープにノードを足すだけで、同じ監視が新しいノードにもかかります。監視する台数が多いときは、「スコープを先に設計し、監視はスコープ単位で作る」のが基本になります。
- **同じ相手に同じ種類の監視を2つかけると、1つの障害でメールが2通届きます。** 監視を作り直すときや、移行で新しい設定に切り替えるときは、古い方を必ず無効にします。
- 実行間隔を短くすると早く気づけますが、マネージャーと相手の負担が増えます。台数が多い環境では、「どれだけ早く気づく必要があるか」から間隔を決めます。

## Step 6：画面に入れない・監視は異常なのに動いている・メールが来ない

### やること

障害を3つ仕込みます。**コマンドは示しません。** 表を埋め、1つ直すたびに、**予想 → 確かめたコマンドや画面 → 原因 → 直したこと**をメモに残します。

**Proxmox の Shell**

```bash
# このハンズオンのフォルダに移動する
cd /root/labs/202612-hinemos-manager
# 障害を仕込む（中身は答えなので、先に読まない）
bash break.sh
```

| 確かめること | 最初 | 直した後 |
|---|---|---|
| ブラウザで Hinemos の Web 画面にログインできる | | |
| lab-srv1 の `PING-LAB` が「情報」になる | | |
| 作業PC から lab-srv1 に SSH できる | | |
| lab-srv1 を止めると、lab-mail の `labadmin` にメールが届く | | |

<details>
<summary>ヒント：考え方</summary>

- Step 2 の表を思い出します。**画面・監視・メールは、それぞれ別のサービス**が受け持っています。どれが動いていないかを、`systemctl` で確かめます。
- 「Ping が返らない」ことと「サーバーが止まっている」ことは、同じではありません。lab-srv1 に SSH できるかどうかで、切り分けられます。
- メールを送るのは Hinemos ですが、受け取って配るのはメールサーバー（lab-mail）です。Hinemos のログ（`/opt/hinemos/var/log/hinemos_manager.log`）にも手がかりが出ます。

</details>

### 期待される結果

3つとも直せたら、答えを確かめます。

<details>
<summary>Web 画面にログインできない原因</summary>

hinemos-mgr の **`hinemos_web`（Web クライアント）が止まっていました**。

**hinemos-mgr**

```bash
# Hinemos の3つのサービスの状態を表示する
systemctl is-active hinemos_pg hinemos_manager hinemos_web
# Web クライアントを起動する
sudo systemctl start hinemos_web
```

`hinemos_manager` は動いていたので、**画面に入れない間も監視は続いていました**。ログインし直すと、止まっていた間のイベントも監視履歴に残っています。「画面が見えない＝監視が止まった」ではありません。

</details>

<details>
<summary>lab-srv1 が「危険」なのに、SSH はできる原因</summary>

lab-srv1 が **ping に返事をしない設定**（`net.ipv4.icmp_echo_ignore_all=1`）になっていました。サーバーは動いていますが、Hinemos から見ると ping が返らないので「危険」になります。

**lab-srv1**

```bash
# ping に返事をしない設定になっていないか表示する（1 なら返事をしない）
sysctl net.ipv4.icmp_echo_ignore_all
# 返事をするように戻す
sudo sysctl -w net.ipv4.icmp_echo_ignore_all=0
```

`sysctl -w` の設定はメモリの上だけにあるので、**lab-srv1 を再起動しても元に戻ります**。ただし、それは「直した」のではなく「消えた」だけです。本番では同じ設定が `/etc/sysctl.d/` のファイルや、ファイアウォールのルールに書かれていることが多く、その場合は再起動しても直りません。再起動で直ったときも、**何が原因だったか**（今回なら `sysctl` の値）を確かめてから終わりにします。

現場では、ファイアウォールやサーバーの設定で ping を止めていることがよくあります。その場合は、Ping 監視の代わりに、**実際に使うサービスのポートに接続できるか**を見る監視（サービス・ポート監視）を使います。監視の方法は、「何が動いていれば正常と言えるか」から選びます。

</details>

<details>
<summary>メールが届かない原因</summary>

**lab-mail（メールサーバー）の postfix が止まっていました**。Hinemos は監視も通知も正しく動いていて、監視履歴にはイベントが出ます。渡す相手のメールサーバーが受け取らないので、送れなかっただけです。

**hinemos-mgr**

```bash
# Hinemos のログから、メールの送信に関する行を探す（送信に失敗した記録が出る）
sudo grep -i mail /opt/hinemos/var/log/hinemos_manager.log | tail -5
# メールサーバーの 25 番に届くか（Step 4 の①と同じ確かめ方）
curl -sS smtp://172.30.0.25:25 --mail-from admin@hinemos.com --mail-rcpt labadmin@lab.example -T /tmp/testmail.txt && echo 送信OK
```

**Proxmox の Shell**

```bash
# lab-mail の postfix の状態を表示する
ssh -i /root/.ssh/lab_hinemos -o StrictHostKeyChecking=accept-new labadmin@172.30.0.25 'systemctl status postfix --no-pager | head -3'
# lab-mail の postfix を起動する
ssh -i /root/.ssh/lab_hinemos -o StrictHostKeyChecking=accept-new labadmin@172.30.0.25 'sudo systemctl start postfix'
```

本番でも同じで、メールサーバーが止まっていたり、マネージャーからの 25 番がファイアウォールで止められていたりすると、こうなります。**通知の経路のどこで止まったか**を、「監視履歴にイベントはあるか（Hinemos までは正常）」→「Hinemos のログに送信の失敗があるか」→「メールサーバーの 25 番に届くか」の順に確かめます。メールサーバーは別の担当者が管理していることが多いので、どこまでが自分の側で正常かを示せると、問い合わせが早く進みます。

</details>

### 何が起きているか

- 監視の仕組みは、**監視する（マネージャー）・記録する（DB）・見せる（Web クライアント）・知らせる（メール）**の部品が、それぞれ別に動いています。どこかが止まったときに、どの部品の問題かを最初に切り分けると、早く原因にたどり着けます。
- 監視の「異常」は、相手の異常とは限りません。**監視の経路の異常**（ping が止められている、ファイアウォールで落とされている）でも、同じ「危険」になります。

## 撤去の前に：考えてみる問い

（🔍 は環境で確かめられる問い。撤去の前に取り組む）

まず何も見ずに自分の答えをメモに書き、そのあとで確かめたり調べたりします。「調べる前」と「調べた後」の答えは分けて残します。

- 🔍 Step 4 の `PING-SRV1`（実行間隔1分）で、lab-srv1 が止まってから「危険」のメールが届くまでに、最大で何分かかるでしょうか。通知の「重要度変化後の初回通知」のカウントを 3 にすると、どう変わるでしょうか。監視する台数が多い環境では、どちらにしますか。
- 🔍 Step 2 の `ss` に出てきた待ち受けのポートのうち、firewalld で開けなかったものは何でしょうか。それぞれ、開けたままにすると何が困るでしょうか。
- 監視の対象が何十台・何百台とあるとき、ノードを1台ずつ画面で登録するのは現実的ではありません。どんな方法がありそうでしょうか。
- Hinemos のマネージャー自身が止まったら、誰がどうやって気づくでしょうか。
- Hinemos のマネージャーにウイルス対策ソフトを入れるとき、気をつけることは何でしょうか。

## 撤去

### VM を削除する

**Proxmox の Shell**

```bash
# このハンズオンのフォルダに移動する
cd /root/labs/202612-hinemos-manager
# VM 4台・snippets・持ち出した tar を削除し、残っていないか表示する
bash destroy.sh
```

```
VM 931: 停止・削除
VM 932: 停止・削除
VM 933: 停止・削除
VM 939: 停止・削除
...
==> 確認（何も表示されなければ撤去完了）
```

「確認」の下に何も表示されなければ完了です。念のため、VM の一覧でも確かめます。

**Proxmox の Shell**

```bash
# 931・932・933・939 が無いことを確かめる（9000・9010・9100 は残っていてよい）
qm list
```

### 残すもの

| 残すもの | 理由 |
|---|---|
| テンプレート 9010（Oracle Linux 9） | シリーズの次の回で使う |
| 内部ブリッジ `vmbr30` | シリーズの次の回で使う。不要になったら `envs/proxmox-nat/remove-nat-bridge.sh` で元に戻す |
| ホスト用の鍵 `/root/.ssh/lab_hinemos` | シリーズの次の回で使う |

次の回では、`collect-packages.sh` と `install-manager.sh`（[envs/202612-hinemos-manager](https://github.com/koikoi1998/koikoi-blog-20260723/tree/main/envs/202612-hinemos-manager)）で、Step 2 の終わりの状態までまとめて作り直します。
