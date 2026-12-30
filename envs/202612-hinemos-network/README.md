# 202612-hinemos-network 環境

ハンズオン「Hinemos でネットワーク機器を監視し、Syslog と SNMP トラップを受ける」用の環境コード。
シェルスクリプトの実行場所は Proxmox の Shell（root）。CML のラボ（*.yaml）は CML の Web 画面で Import する。

| ファイル | 役割 |
|---|---|
| vars.sh | 設定値。`CI_PASSWORD` は必ず変更する。`MON_BRIDGE`・`MON_NET` は既存のブリッジ・ネットワークと重ならないこと |
| setup-monitor-net.sh | 監視用のブリッジ `vmbr31`（ホストにアドレスを付けない閉じたネットワーク）を作り、CML の VM（9100）の net1 をつなぐ。シリーズの後の回でも使うので撤去の対象にしない |
| remove-monitor-net.sh | 上を元に戻す（CML の net1 を外し、`vmbr31` を消す） |
| create.sh | VM 2台を作る：951 hinemos-mgr（net0 = 172.30.0.40 管理用、net1 = 172.31.0.40 監視用）、959 lab-dl（172.30.0.49、ゲートウェイあり） |
| setup-manager.sh | lab-dl でパッケージを集め、hinemos-mgr にオフラインで Hinemos を入れる（1本目の Step 1・2 と同じ） |
| collect-packages.sh / install-manager.sh | setup-manager.sh が VM の中で実行する（2本目と同じ内容） |
| nw-basics.yaml | Step 2〜4 の CML ラボ。R1（iol-xe）・SW1（ioll2-xe）・外部接続（bridge1）。IP だけ設定済み |
| nw-trouble.yaml | Step 5 の CML ラボ。監視の設定が入っていて、問題が2つ入っている（答えになるので先に読まない） |
| break.sh | Step 5 で、マネージャー側に障害を1つ仕込む |
| destroy.sh | VM・snippets・持ち出した tar を削除し、残っていないか表示する |

| アドレス | 機器 |
|---|---|
| 172.31.0.40 | hinemos-mgr の監視用 NIC |
| 172.31.0.11 | R1 Ethernet0/0 |
| 172.31.0.12 | SW1 Vlan1 |

前提：テンプレート 9010、`vmbr30`（envs/proxmox-nat）、CML の VM 9100（envs/cml）、`/root/lab_ed25519.pub`、ストレージ `local` で snippets が有効。
CML の中で、Cockpit（`https://<CMLのIP>:9090`）からブリッジ `bridge1`（ポートは net1 の NIC、IPv4 無効・IPv6 無視）を作っておく（記事の準備2）。

```bash
bash setup-monitor-net.sh                                   # 監視用のネットワーク（一度だけ）
nano vars.sh && bash create.sh && bash setup-manager.sh     # 構築
bash destroy.sh                                             # 撤去（最後の「確認」に何も表示されなければ完了）
```
