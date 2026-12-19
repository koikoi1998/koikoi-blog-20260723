# 202612-vlan-trunk 環境

ハンズオン「VLANでスイッチを分割し、トランクの中身を見る」用の環境コード。実行場所は Proxmox の Shell（root）。

| ファイル | 役割 |
|---|---|
| vars.sh | 設定値。`CI_PASSWORD` は必ず変更する。環境が違う場合は TEMPLATE_ID・UPLINK_BRIDGE・SNIPPET_* も直す |
| create.sh | VLAN 対応ブリッジ・管理用ブリッジと VM 3台（931〜933）を作る。VLAN は手順の中で設定する |
| break.sh | 障害を仕込む（1〜3）/ 正しい状態に戻す（reset） |
| destroy.sh | VM・ブリッジ・snippets を削除し、残っていないか表示する |

前提：テンプレート 9000、`/root/lab_ed25519.pub`、ストレージ `local` で snippets が有効。

```bash
nano vars.sh && bash create.sh   # 構築
bash destroy.sh                  # 撤去（最後の「確認」に何も表示されなければ完了）
```
