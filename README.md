# koikoi lab notes

自分のスキルアップのための、ハンズオンと学習記録のサイト（Astro + Vercel）。
記事はすべてClaudeが書き、自分はハンズオンを実施してテキスト（.txt）でメモを残す。

> 2026-12-08 に方針を変更し、サイトを作り直した。それまでの記事336本・英語版・クイズ・大学ページは
> git タグ `archive/v1` に残してある（`git checkout archive/v1 -- <パス>` で取り出せる）。

## 運用ルール

- **進行中のハンズオンは1本だけ。** まとめが公開されて `status: done` になるまで、次のハンズオンは作らない。
- 1ハンズオンは60〜90分で、1回で終わる量にする。
- 作ったリソースは、ハンズオンの最後に必ず撤去する（撤去の手順は毎回記事に含める）。

## 1サイクルの流れ

| # | 誰が | やること |
|---|---|---|
| 1 | 自分 | 学びたいテーマを伝える（「〇〇のハンズオンを作って」） |
| 2 | Claude | `npm run new` で枠を作り、ハンズオン記事と環境コード（`envs/<lab-id>/`）を書く |
| 3 | 自分 | ハンズオンを実施し（環境は自宅の Proxmox が基本）、疑問・つまずき・学んだことを .txt に書いてリポジトリ直下に置く（`status: doing` にする） |
| 4 | Claude | メモを `memo/YYYYMMDD.txt` に移し（個人情報・自宅の値は伏せ字にする）、それを元に補足解説（`notes/`）を書く。手順の誤りがあればハンズオン記事も直す |
| 5 | 自分 | 補足を読み（最低限、各記事の冒頭の「結論」だけでもよい）、さらに疑問があれば新しい .txt に書いて4に戻る |
| 6 | Claude | 補足をすべて読んだら「まとめて」。まとめ記事（`summary.md`、最後に復習カード）を書き、`scripts/make-anki.py` で Anki 用の `.apkg` を作り、`status: done` にする。メモとログは `memo/_history.md` に要点をまとめて削除する |
| 7 | 自分 | まとめ記事のリンクから `.apkg` を iPhone の Safari でダウンロードし、AnkiMobile に取り込んで移動時間に復習する |

## シリーズ

ハンズオンは、続けて読む流れごとにシリーズに分ける（定義は `src/lib/series.ts`、一覧は `/series/`）。

| シリーズ | 内容 | 状態 |
|---|---|---|
| ネットワークの基礎 | Linux と Cisco IOS（CML）で、CCNA の範囲を作って壊して直す | 6本済。次は OSPF（Hinemos シリーズの後に再開） |
| Hinemos で運用管理を学ぶ | 構築と監視の基本 → サーバー監視 → ネットワーク機器と Syslog → ジョブ → 移行の段取り（全5本の予定） | 1本目を作成済み・未着手（202612-hinemos-manager） |

## 次にやりたいハンズオン（候補）

進行中のハンズオンが終わってから、1本ずつ選ぶ。ここは候補を書き留めるだけで、カリキュラムにはしない。

**まず CCNA の範囲を、暗記ではなく「作れる・直せる」状態にする。** 範囲は [CCNA 200-301 v2.0 の出題範囲](https://learningcontent.cisco.com/documents/marketing/exam-topics/200-301_CCNA_v2.0_Exam_Topics_PDF.pdf)（2027-02-03 開始）に合わせる。終わったら CCNP 相当の範囲に進む。

試験の合格ではなく実務力が目的なので、機器の操作と仕組みの両方を扱う：

- **Cisco IOS**（Proxmox 上の仮想ラボ CML-Free）：スイッチ・ルーターの設定と `show` での切り分け。STP・EtherChannel・HSRP・L2 セキュリティなど、Linux では現場と同じ形で再現しにくいもの。
- **Linux**（VM・Linux Bridge・tcpdump）：パケットの中身を見て仕組みを理解する。サーバー側の設定。
- CML が動かない場合は、操作が Cisco に近い FRRouting を Linux で使う。

| テーマ | v2.0 の項目 | 状態 |
|---|---|---|
| ルーティングの基本・ARP・NAT | 2.4 / 3.1 | 済（202612-linux-router-basics） |
| VLAN・トランク・VLAN 間ルーティング | 2.1 / 2.2 | 済（202612-vlan-trunk） |
| Cisco IOS の基本操作（SVI・SSH・設定の保存と転送・CDP/LLDP） | 2.1 / 2.3 / 2.4 / 4.1 / 4.2 | 済（202612-cisco-ios-basics） |
| STP と EtherChannel（LACP） | 2.1 / 2.5 | 済（202612-stp-etherchannel） |
| サブネット設計とスタティックルート（フローティング含む） | 1.3 / 3.1 / 3.2 | 済（202612-static-routing） |
| OSPF | 3.3 | |
| IPv6（アドレス・スタティック・OSPFv3） | 1.4 / 3.2 / 3.3 | |
| DHCP（サーバー・リレー）と DNS レコード | 1.7 / 4.4 | |
| NAT/PAT と ACL | 4.3 / 4.6 | |
| L2 セキュリティと AAA | 4.1 / 4.7 | |
| ゲートウェイの冗長化（HSRP/VRRP）と運用（syslog・SNMP・Ansible） | 3.4 / 5.3〜5.6 | |
| 総合演習：要件から構築し、障害を切り分ける | 全体 | |

無線・ケーブル・PoE・IPsec の説明・AI の項目は、実機での再現が難しいので、関係するハンズオンの補足と復習カードで扱う。

**CCNA の範囲が終わってから選ぶもの**

- **Windows Server の AD と DNS**：ドメインコントローラーを立ててサーバーを参加させ、名前解決とログオンで何が起きているかを見る。DNS の設定ミスによる障害も切り分ける。
- **Linux サーバーの基本運用**：サービス・ログ・ディスク（LVM）を扱い、起動しないサービスやディスクの逼迫を自分で切り分ける。
- **サーバー側の NIC の冗長化**：Linux の bonding と Windows の NIC チーミング。
- **SSH トンネル・ポート転送とファイアウォール**：踏み台からどこまで届くか、なぜファイアウォールをすり抜けられるのか、悪用されると何ができ、どう防ぐか（sshd の設定・監視）。
- **Linux カーネルの仕組み**：ネットワークスタック（ルーティング・ARP・netfilter）を中心に、カーネルが何をしているかを観察する。
- **Windows のキッティングと sysprep**：テンプレート（ゴールデンイメージ）を sysprep で一般化し、応答ファイルで展開する。VM をスクリプトで作る候補と合わせて検討する。
- **コマンドを自分のものにする練習**：記事のコマンドをコピーせず、要件（「クライアントを3台にする」「別のセグメントを足す」など）だけを見て、自分で qm のコマンドやスクリプトを組み立てる。
- **チームで使う検証環境の仕組み**：要件に合わせて VM を作るスクリプトと、ほかの人が使える手順書を作る。複数人が同じ基盤を使うときの VMID・ブリッジ・IP の割り当て、Proxmox のユーザー・プール・権限、vendor-data でのパラメーター化。
- **VM をスクリプトで作る力を自分のものにする**（Proxmox の `qm` で自分でスクリプトを書くところまでは 202612-vm-build-script で実施）：GitHub や Claude が無い職場でも、自分でスクリプトを書いて VM を作れるようにする。Web 画面で手作業 → テンプレート化・cloud-init → `qm` コマンド → 自分でスクリプトを書く、の順。職場の検証環境は ESXi と Proxmox、案件では Hyper-V や Nutanix もあるので、どの基盤でも通用する考え方（テンプレート＋作成時の設定の流し込み）を軸にし、その後 Windows のテンプレート（sysprep＋応答ファイル）や ESXi（PowerCLI）に広げるかを検討する。

## フォルダ構成

```
src/content/handson/<lab-id>/   1ハンズオン = 1フォルダ（lab-id は YYYYMM-英小文字スラッグ）
  index.md                      ハンズオン記事
  memo/YYYYMMDD.txt             実施メモ（.md 以外はサイトに公開されない。ただし GitHub 上では見える）
  notes/01-xxx.md               補足解説（必要な数だけ）
  summary.md                    まとめ
envs/<lab-id>/                  ハンズオン環境のコード（docker-compose / Terraform / Proxmox 用スクリプトなど）
envs/proxmox-template/          Proxmox 共通の cloud-init テンプレート（9000 Ubuntu・9010 Oracle Linux 9）
envs/proxmox-nat/               Proxmox 共通の NAT 用内部ブリッジ（vmbr30）
templates/                      記事・メモ・環境READMEのひな形
scripts/new-lab.mjs             新しいハンズオンの枠を作るスクリプト
src/pages/                      トップページ（状態ごとの一覧＝サイトマップ）と記事ページ
src/lib/handson.ts              ハンズオン単位にまとめる処理
src/lib/series.ts               シリーズの定義（キー・名前・説明）。各ハンズオンは frontmatter の series でここを指す
CLAUDE.md                       Claude が記事を書くときのルール
```

トップページは各ハンズオンの `status`（未着手 / 実施中 / 完了）ごとに、ハンズオン → 補足 → まとめのツリーを自動で表示する。サイトマップを手で更新する必要はない。
シリーズのページ（`/series/`）は、シリーズごとにハンズオンを公開日の古い順（＝読む順）に自動で並べる。記事のページにも、シリーズの何番目かと、同じシリーズのハンズオンの一覧が出る。

## コマンド

```bash
npm install                                         # 初回のみ
npm run new -- 202612-nginx-reverse-proxy "タイトル" # 新しいハンズオンの枠を作る
npm run dev                                         # http://localhost:4321 でプレビュー
npm run build                                       # 本番ビルド（frontmatter の誤りもここで検出される）
```

削除した記事がプレビューに残るときは `rm -rf node_modules/.astro` でキャッシュを消す。

## デプロイ

`main` ブランチに push すると Vercel が自動でデプロイする。
