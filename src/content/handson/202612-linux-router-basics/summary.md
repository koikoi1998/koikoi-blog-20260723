---
title: "まとめ：Linuxルーターで2つのネットワークをつなぎ、パケットの流れを目で見る"
description: "つながらない状態から1つずつ直して見えたこと、つまずいたところ、補足で深掘りしたことと復習カード"
kind: summary
tags: [network, routing, arp, nat, tcpdump, linux, proxmox]
pubDate: 2026-12-16
---

## 何をやったか

Proxmox 上に cloud-init テンプレートを作り、スクリプトでルーター VM 1台とクライアント VM 2台（A・B）を作りました。わざとつながらない状態から始めて、次の順に直しました。

| Step | 状態 | 原因と直し方 | 見えたもの |
|---|---|---|---|
| 1 | A → B が即エラー | A に経路が無い | `Network is unreachable`。パケットは1つも出ていない |
| 2 | ルーターまでは届く | A にデフォルトゲートウェイを設定 | A が ARP で探すのは B ではなくゲートウェイ |
| 3 | B まで届くが返事が無い | ルーターで `ip_forward=1` | B に帰りの経路が無く、返事が出ていない |
| 4 | 疎通する | B にもデフォルトゲートウェイを設定 | ルーターの前後で MAC だけ入れ替わり、TTL は 64 → 63 |
| 5 | インターネットから返事が来ない | ルーターで masquerade（NAT） | conntrack の表で戻りの通信を A に戻している |

## 学んだこと

- **「届かない」には「送信すらされない」と「送ったが返事が来ない」がある。** 前者は自分の経路の問題で、後者は途中か相手か帰り道の問題です。Linux の `Network is unreachable`、Windows の「転送に失敗しました。一般エラーです。」は前者、「要求がタイムアウトしました。」は後者です。最初はタイムアウトを「送信すらされない」と思い込んでいました。
- **L2 は「次に渡す相手」、L3 は「最終的な宛先」。** CCNA で暗記した「MAC はホップごとに変わり、IP は変わらない」を、ルーターの eth1 と eth2 のキャプチャで実際に見比べられました。ログでも、ルーター自身への ping は `ttl=64`、B への ping は `ttl=63` で、1ホップ分の差が出ていました。
- **行きと帰りの経路は別々に決まる。** Step 3 の「リクエストは B に届いているのに返事が出ていない」は、経路上の各地点で tcpdump して順に追うと原因の場所がわかります。現場の切り分けもこの手順です。
- **NAT は「どこから出ていく通信か」で絞る。** `oifname "eth0"` があるので、A → B の通信は書き換わりません。戻りの通信は conntrack の表で元の宛先に戻されていて、ステートフルファイアウォールや AWS のセキュリティグループと同じ仕組みです。
- **Linux はホストとしての既定で転送しない（`ip_forward=0`）。** Windows Server も同じで、ルーターにするには明示的に有効にします。

## つまずいたところと原因

| つまずき | 原因 | 学び |
|---|---|---|
| Proxmox ホストで `curl: (6) Could not resolve host` | ホストに DNS サーバーが設定されていなかった | `/etc/resolv.conf` を見て自分で切り分けられた。Proxmox ホストは DHCP ではなく固定設定で、DNS は「システム → DNS」で管理する |
| NIC が ens18 ではなく eth0 だった | cloud-init が MAC アドレスを見て eth0 に名前を付け替えている | NIC の名前は OS と仕組みで変わる。`ip addr` の altname（enp0s18）が本来の名前 |
| lab-client-b で tcpdump が「No such device」 | `eht0` の打ち間違い | エラーを読み、インターフェース名を `ip -br addr` で確かめる |
| なぜ 127.0.0.1 に接続すると A に届くのかわからなかった | Tera Term 1 の SSH 接続の中を通して、lab-router が A に接続している | TCP の接続は3本あり、データだけが中継されている。ファイアウォールから見えるのは SSH の接続だけ |
| 考えてみる問いを解く前に VM を消してしまった | 記事の構成で問いが撤去の後にあった | 問いを撤去の前に移し、環境で確かめられる問いに 🔍 を付けた |
| キャプチャに `who-has 8.8.8.8` の ARP が並んだ | DNS の問い合わせが eth0 に固定されていて、経路が無いと宛先そのものを ARP で探す | 想定外の出力も、経路の考え方で説明できる |

考えてみる問いは、マスク /16 と NAT の送信元の2問を調べずに正解できました。Windows で NIC 2枚にデフォルトゲートウェイを設定する問いは、「どちらへ送るかわからなくなる」と答えましたが、実際は **メトリックの小さい方だけを使い、Dead Gateway Detection で切り替わるのが「不安定」の正体**でした。

## 補足で深掘りしたこと

- **準備まわり**：SSH の鍵認証の流れと、秘密鍵のファイルに公開鍵も入っていること（[01](/handson/202612-linux-router-basics/notes/01-setup-commands)）、作業PC の公開鍵が cloud-init 経由で VM に届く流れ（[05](/handson/202612-linux-router-basics/notes/05-key-delivery)）、cloud-init の仕組みと instance-id（[10](/handson/202612-linux-router-basics/notes/10-cloud-init)）、スクリプトの中身と職場で使うときに直す場所（[11](/handson/202612-linux-router-basics/notes/11-scripts)）
- **名前解決**：glibc と `getent hosts`、「名前の問題か通信の問題か」の分け方（[02](/handson/202612-linux-router-basics/notes/02-proxmox-dns)）
- **NIC**：予測可能な名前、PCI のスロット、MAC アドレスの決まり方と手動で指定するときの決まり、Windows の NIC 名（[03](/handson/202612-linux-router-basics/notes/03-nic-names)）
- **SSH ポート転送**：3本の TCP 接続と SSH のチャネル、VPN との違い（[06](/handson/202612-linux-router-basics/notes/06-ssh-port-forwarding)）
- **見え方の違い**：`ip -br addr` と `ip addr`（[07](/handson/202612-linux-router-basics/notes/07-ip-br-addr)）、Windows の ping のメッセージ（[08](/handson/202612-linux-router-basics/notes/08-windows-ping-messages)）
- **考えてみる問いの答え合わせ**：再起動で消える設定の残し方、Proxy ARP、Dead Gateway Detection と strong host model（[09](/handson/202612-linux-router-basics/notes/09-questions-review)）

## 次に学ぶとよいこと

- SSH のポート転送で「踏み台から届く範囲」がどこまで広がるか。便利さと危険さを、ファイアウォールと sshd の設定から確かめる。
- 今回はコマンドで一時的に設定したルーティング・転送・NAT を、netplan・`/etc/sysctl.d/`・`/etc/nftables.conf` に書いて、再起動しても残る形にする。
- VM をスクリプトで作る手順を、テンプレート作り（Linux は cloud-init、Windows は sysprep）から自分で書けるようにする。

## 復習カード

[Anki 用のファイル（.apkg）をダウンロード](/anki/202612-linux-router-basics.apkg)

| 問い | 答え |
|---|---|
| ゲートウェイを設定していないホストから、別のネットワークに ping すると何が起きる？ | 経路が無いので OS が即エラー（Linux は `Network is unreachable`）。パケットは1つも送信されていない |
| A が別のネットワークの B に送るとき、ARP で MAC アドレスを探す相手は？ | デフォルトゲートウェイ。フレームの宛先 MAC はゲートウェイ、宛先 IP は B |
| ルーターを1つ通ると、MAC・IP・TTL はそれぞれどうなる？ | MAC は出口で ARP し直して付け替え、IP は変わらない。TTL は1減る（64 → 63） |
| Linux を、自分宛てでないパケットを転送するルーターにする設定は？ | `net.ipv4.ip_forward=1`。既定は 0 で、自分宛てでないパケットは捨てる |
| リクエストは B に届いているのに、B から返事が出ていない。まず疑うことは？ | B の帰りの経路（デフォルトゲートウェイ）。行きと帰りの経路は別々に決まる |
| NAT が無いと、A からインターネットへの ping の返事が戻らないのはなぜ？ | 上流のホームルーターが 192.168.10.0/24 への経路を知らないから。masquerade で送信元をルーターの IP に変える |
| A のマスクを /16 にすると、ゲートウェイがあっても B に届かないのはなぜ？ | B を同じネットワークと判断して B の MAC を直接 ARP で探すが、ARP のブロードキャストはルーターを越えないから |
| Proxmox ホストで `curl: (6) Could not resolve host` が出た。意味と直し方は？ | 名前を IP に変換できず、まだ通信していない。ホストは固定設定なので Web 画面の「システム → DNS」で DNS サーバーを設定する |
| Windows で NIC 2枚の両方にデフォルトゲートウェイを設定すると不安定になる理由は？ | メトリックの小さい方だけが使われ、もう片方の先に届かない。TCP の失敗が続くと Dead Gateway Detection で切り替わる |
| cloud-init が2回目以降の起動でユーザー作成などを繰り返さないのはなぜ？ | meta-data の instance-id を `/var/lib/cloud` に記録し、同じ ID なら初期設定済みと判断するから |
