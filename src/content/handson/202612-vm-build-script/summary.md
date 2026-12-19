---
title: "まとめ：VM の作成をスクリプトにする"
description: "qm で1台ずつ手で作った手順を自分でスクリプトにし、ルーターの設定を user-data で流し込んだ。わかったこと、つまずいたところと復習カード"
kind: summary
tags: [proxmox, qm, cloud-init, bash, script]
pubDate: 2026-12-19
---

## 何をやったか

[前回のハンズオン](/handson/202612-linux-router-basics)と同じ構成（ルーター1台・クライアント2台）を、今回は自分で作りました。

| Step | やったこと | 結果 |
|---|---|---|
| 1 | `qm clone`・`qm set`・`qm start` を1行ずつ打って lab-client-a を作る | 初めてコマンドで VM を作れた。`qm cloudinit dump` で、Proxmox が VM に渡す設定の中身を見た |
| 2 | ルーターの転送と NAT を user-data に書き、`--cicustom` で渡してルーターを作る | ルーターを起動した時点で、クライアントからインターネットに出られた |
| 3 | 手順を vars.sh・create.sh・destroy.sh にまとめて実行 | 手で作った VM はスキップされ、足りない lab-client-b だけが作られた |
| 4 | ルーターを再起動 | 転送と NAT が残っていた（前回は消えていた） |
| 5 | 全部消して create.sh 1回で作り直す | 手作業なしで、元の環境に戻った |

## 学んだこと

- **GUI でやっていたことは、すべてコマンドでできる。** Web 画面も `qm` も同じ API を操作していて、`qm config` で見える項目名が、そのまま `qm set` のオプション名になっています。
- **cloud-init はプログラム、user-data は指示書。** Windows で言えば、セットアップと応答ファイル（unattend.xml）の関係です。Proxmox の `--ciuser`・`--ipconfig` は指示書を作るための入力で、`--cicustom user=` を使うと、指示書を丸ごと自分のものに置き換えます。
- **設定を再起動後も残すには、起動時に読まれるファイルに書く。** 前回の `sysctl -w`・`nft add` はメモリ上の設定だったので消えました。今回は `/etc/sysctl.d/` と `/etc/nftables.conf` に書いたので残りました。cloud-init は2回目の起動では何もせず、OS がファイルを読んでいるだけです。
- **「あればスキップ」で作るスクリプトは、正常に最後まで動いたときだけ冪等。** 途中で止まった VM もスキップされてしまいます。あるべき状態と比べて違うところだけ直すのが、構成管理ツールの考え方です。

## つまずいたところと原因

| つまずき | 原因・わかったこと |
|---|---|
| コピーすれば進むが、自分のものになっている感覚がない | コマンドの「形」と「何ができるか」を覚えないまま、記事を写していた。オプションは覚えなくてよいが、記事を見ずにやりたいことから組み立てる練習が要る |
| qm が何なのか、どこまで覚えればよいのかわからなかった | QEMU/KVM Virtual Machine Manager の略で、Proxmox 専用。覚えるのは `qm <やること> <VMID>` という形と、よく使う「やること」だけ |
| cloud-init と user-data の違いがあいまいだった | プログラムと指示書の違い。現場の「cloud-init に書く」は、指示書（user-data）のことを指している |
| snippets が何か、拡張子で種類を判断しているのかがわからなかった | VM の設定から参照する小さなファイルの置き場所。種類の区別はフォルダで、`content` は Proxmox がその用途に使ってよいかの許可 |
| 実施後にスクリプトの不具合が見つかった | create.sh がルーターの user-data を毎回作り直していた。Proxmox は instance-id を user-data と network-config の中身から計算するので、作り直すたびに ID が変わり、次の `qm reboot` で cloud-init が初期設定をやり直していた |

考えてみる問いは4問とも調べずに答え、1〜3問目は正解でした。2問目（途中で止まった VM）は、「あるべき状態と比べて足りなければ直す」という構成管理ツールと同じ直し方を自分で考えられました。4問目は、`--cicustom user=` が Proxmox の user-data を丸ごと置き換えることと、足したいだけなら vendor-data を使えばよいことが抜けていました。3問目は原則としては正解でしたが、上の不具合のせいで、実際の手順では予想と違う結果になる問いでした。

## 補足で深掘りしたこと

- **コマンド**：qm・pct・pvesm・pvesh の意味、`grep -A`・`^`、ヒアドキュメントと `read -rsp`（[01](/handson/202612-vm-build-script/notes/01-commands)）
- **snippets**：ストレージの content と置き場所のフォルダ、クラスターでは共有ストレージに置くこと（[02](/handson/202612-vm-build-script/notes/02-snippets)）
- **cloud-init と user-data**：指示書は user-data・network-config・meta-data・vendor-data の4種類（[03](/handson/202612-vm-build-script/notes/03-cloud-init-and-user-data)）
- **GUI と CLI**：何回やるか・ほかの人もやるかで使い分ける。コマンドを自分のものにする4つのステップ（[04](/handson/202612-vm-build-script/notes/04-gui-and-cli)）
- **考えてみる問いの答え合わせ**：途中で止まったときの3つの直し方、instance-id の落とし穴、vendor-data（[05](/handson/202612-vm-build-script/notes/05-questions-review)）

## 次に学ぶとよいこと

- 記事のコマンドを写さずに、要件（「クライアントを3台にする」「セグメントを1つ足す」）だけを見て、自分で qm のコマンドやスクリプトを組み立てる。
- ルーターの user-data を、`--ciuser`・`--sshkeys`＋vendor-data の形に書き換える（パスワードのハッシュをファイルに書かずに済み、Web 画面の Cloud-Init タブもそのまま使える）。
- ほかの人が使う前提で、VMID・ブリッジ・IP の割り当てを衝突させない作り方と、手順書の書き方を考える。

## 復習カード

[Anki 用のファイル（.apkg）をダウンロード](/anki/202612-vm-build-script.apkg)

| 問い | 答え |
|---|---|
| Proxmox VE の `qm` コマンドは何の略で、何を操作するコマンド？ | QEMU/KVM Virtual Machine Manager の略。Proxmox 専用で、VM の作成・設定・起動・停止・削除ができる。コンテナは `pct`、ストレージは `pvesm` |
| Proxmox VE で、テンプレート（VMID 9000）から VMID 922 の VM を作り、cloud-init のユーザーと IP を設定して起動する、という流れで使う qm のコマンドを順に3つ挙げると？ | `qm clone 9000 922 --name 名前` → `qm set 922 --ciuser ... --ipconfig0 ip=...,gw=...` → `qm start 922` |
| Proxmox VE で、Web 画面で作った VM の設定が `qm set` のどのオプションに当たるかを調べるには、何を実行する？ | `qm config <VMID>`。表示される項目名（`net0`・`ipconfig0`・`ciuser` など）が、そのまま `qm set` のオプション名になっている |
| Linux の VM で使う cloud-init と user-data は、それぞれ何？ Windows で言うと何に当たる？ | cloud-init は VM の中で初回起動時に動くプログラム、user-data はそのプログラムへの指示書（ファイル）。Windows のセットアップ（sysprep 後の初回起動）と応答ファイル（unattend.xml）の関係 |
| Proxmox VE で VM に `--cicustom "user=local:snippets/xxx.yaml"` を設定すると、`--ciuser`・`--sshkeys` で設定した値はどうなる？ | 使われなくなる。Proxmox が作る user-data が、指定したファイルに丸ごと置き換わるため。足したいだけなら `--cicustom "vendor=..."`（vendor-data）を使う |
| Proxmox VE で自分の cloud-init 設定ファイルを `local:snippets/xxx.yaml` として使うには、ストレージ `local` で何をしておく必要がある？ | ストレージの content に snippets を追加する（`pvesm set local --content <元の値>,snippets`）。置き換えなので元の値も並べる。ファイルは `/var/lib/vz/snippets/` に置く |
| Ubuntu のルーター（nftables で NAT）で、`sysctl -w net.ipv4.ip_forward=1` と `nft add` で入れた設定は再起動で消える。再起動後も残すには、それぞれどこに書く？ | 転送は `/etc/sysctl.d/` の下のファイル（例：`90-lab-router.conf`）、NAT は `/etc/nftables.conf` に書き、nftables サービスを有効（`systemctl enable nftables`）にする |
| Proxmox VE の cloud-init で、VM の user-data（`--cicustom` のファイルや `--ciuser` の値）を変えてから `qm reboot` すると、VM の中の cloud-init はどう動く？ | 初期設定をすべてやり直す。Proxmox は instance-id を user-data と network-config の中身のハッシュから作るので、中身が変わると新しい VM と判断される（SSH のホスト鍵も作り直される） |
| 「VM が既にあればスキップ」という作りの VM 作成スクリプトを、clone の直後（設定の前）に Ctrl+C で止めてから再実行すると、何が問題になる？ | 設定されていない VM もスキップされ、テンプレートの設定のまま起動される。あるべき状態と比べて違うところを直す、毎回設定する、中途半端なら作り直す、などで防ぐ |
| Proxmox VE の VM に qemu-guest-agent を入れ、`--agent 1` を設定すると何ができるようになる？ VMware では何に当たる？ | Proxmox が VM の中の情報を取れるようになり、Web 画面の「概要」に VM の IP が表示される。`qm agent <VMID> ping` で応答も確かめられる。VMware Tools に当たる |
