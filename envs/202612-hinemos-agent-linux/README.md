# 202612-hinemos-agent-linux 環境

ハンズオン「Hinemos エージェントで Linux サーバーの中を監視する」の環境。

| ファイル | 実行場所 | 役割 |
|---|---|---|
| vars.sh | ― | 設定値。環境が変わったらここだけ直す |
| create.sh | Proxmox の Shell | VM 4台（941 hinemos-mgr・942 lab-srv1・943 lab-srv2・949 lab-dl）を作って起動する。何度実行してもよい |
| setup-manager.sh | Proxmox の Shell | 前回の Step 1・2 をまとめて実行する（lab-dl で集める → hinemos-mgr に持ち込んで入れる）。下の2つを VM に流し込む |
| collect-packages.sh | （setup-manager.sh が lab-dl で実行） | Hinemos のマネージャー・Web クライアント・エージェントと、依存パッケージを集める |
| install-manager.sh | （setup-manager.sh が hinemos-mgr で実行） | オフラインで入れて起動し、80・514・162 を開ける（8083 はハンズオンの中で開ける） |
| break.sh | Proxmox の Shell | Step 5 で障害を仕込む（先に中身を読まない） |
| destroy.sh | Proxmox の Shell | 撤去し、残っていないか表示する |

## 前提

- NAT 用ブリッジ `vmbr30`（172.30.0.0/24）：`envs/proxmox-nat/setup-nat-bridge.sh`
- Oracle Linux 9 テンプレート（VMID 9010）：`envs/proxmox-template/create-template-ol9.sh`
- 作業PC の鍵の公開鍵：`/root/lab_ed25519.pub`
- ストレージ `local` で snippets が有効

| VM | IP | ゲートウェイ | メモリ |
|---|---|---|---|
| 941 hinemos-mgr | 172.30.0.40 | 無し | 4GB |
| 942 lab-srv1 | 172.30.0.41 | 無し | 1.5GB |
| 943 lab-srv2 | 172.30.0.42 | 無し | 1.5GB |
| 949 lab-dl | 172.30.0.49 | 172.30.0.1（外に出られる） | 1GB |

## 構築

```bash
# フォルダを作って移動する
mkdir -p /root/labs/202612-hinemos-agent-linux && cd /root/labs/202612-hinemos-agent-linux
# スクリプトを取ってくる
for f in vars.sh create.sh setup-manager.sh collect-packages.sh install-manager.sh break.sh destroy.sh; do curl -fsSLO https://raw.githubusercontent.com/koikoi1998/koikoi-blog-20260723/main/envs/202612-hinemos-agent-linux/$f; done
# CI_PASSWORD を変更する
nano vars.sh
# VM を作る
bash create.sh
# マネージャーを入れる
bash setup-manager.sh
```

## 撤去

```bash
# VM 4台・snippets・持ち出した tar を消し、残っていないか表示する
bash destroy.sh
# 941・942・943・949 が無いことを確かめる
qm list
```
