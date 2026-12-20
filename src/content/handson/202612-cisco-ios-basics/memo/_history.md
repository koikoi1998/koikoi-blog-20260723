# 202612-cisco-ios-basics のやり取りの記録（非公開）

元のメモ（20261220.txt、20261220-2.txt）と Tera Term のログは完了時（2026-12-20）に削除した。原文は git の履歴にある（削除コミットの1つ前）。

## 実施の経過

- 2026-12-20 に作成・実施・完了。障害は3つのうち2つを自力で解決。3つ目は原因の見立ては正しかったが、ラボの不具合で直らず、答えを見た。
- 問いは4問とも「調べる前の答え」：1 ◯、2 ◯、3 △（`reload in` を知らなかった）、4 ◯。
- Step 4（Loopback0 を保存せずに再起動）の操作はログに無い。
- 補足2本を読み、追加の質問なしで完了。

## 実際の環境で分かった事実

- CML 2.11（CML-Free）は AMD の CPU ＋ Proxmox VE 8.4 で動き、IOL・IOL-L2（26.02.1）・Alpine（3.24）が起動した。
- CML の初期設定は IDE（ide2）の ISO を認識しなかった。scsi1 に付け替えて起動し直すと認識した。
- 初期設定の Optional services は `AuthRateLimiter` だけが初期値でオン。ディスクは lv_root 10GB / lv_var 約20.5GB の初期値で進めた。
- 日本語のコメントを IOS のコンソールに貼ると、文字化けして設定モードから抜けた。
- `crypto key generate rsa` は設定モードでは非推奨と表示される（特権モードで打つ）。パスワードに SECURITY WARNING が出るが、設定は入る。
- IOS の SSH クライアントは相手の鍵を覚える。鍵を作り直すと `host key mismatch`。`clear ip ssh pubkey server <IP>` で消す。
- `no ip routing` ＋ `ip default-gateway` の IOL-L2 で、`show ip route` に Default gateway は出るのに、別のネットワークの IP が ARP で Incomplete になり届かなかった。

## 記事に加えた修正

| 修正 | 理由 |
|---|---|
| create-cml.sh の ISO を ide2 から scsi1 に変更 | IDE では認識されなかった |
| ラボの2つの yaml を `no ip routing` から `ip routing` に変更。答えを `ip route 0.0.0.0 0.0.0.0 192.168.99.1` に変更 | 上の不具合。**修正後の構成で直ることは実機で未確認**（持ち主に確認を頼んだが、結果は受け取っていない） |
| IOS のブロックから日本語コメントを外し、直後の箇条書きに変更（CLAUDE.md にも追記） | 文字化けによる誤操作 |

## 受けた質問と答えた場所

| 質問 | 答えた場所 |
|---|---|
| デフォルトゲートウェイを設定しても直らない。シナリオに問題は無いか | 補足01 |
| 考えてみる問いの答え合わせ | 補足02 |
| Optional services・ディスク容量の初期値でよいか | チャットで回答（どちらも初期値のまま） |
