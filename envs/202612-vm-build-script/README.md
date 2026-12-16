# 202612-vm-build-script 環境

ハンズオン「VM の作成をスクリプトにする：前回のルーター環境を、1コマンドで・再起動しても消えない形で作る」の完成版スクリプト。
ハンズオンでは、これと同じものを自分で順に組み立てる。

| ファイル | 役割 |
|---|---|
| vars.sh | 設定値。環境が変わったらここだけ直す |
| create.sh | ブリッジ2つ・ルーター1台（--cicustom の user-data で転送と NAT を永続化）・クライアント2台（ゲートウェイあり）を作って起動。何度実行してもよい |
| destroy.sh | VM・ブリッジ・ルーターの user-data を削除し、残っていないか表示する |

## 前提

- テンプレート（VMID 9000）：`envs/proxmox-template/create-template.sh`
- 公開鍵：`/root/lab_ed25519.pub`
- ストレージ `local` で snippets が有効（`pvesm set local --content <元の値>,snippets`）

## 構築

```bash
nano vars.sh   # CI_PASSWORD を変更
bash create.sh
```

## 撤去と確認

```bash
bash destroy.sh   # 最後の「確認」に何も表示されなければ完了
```

snippets を無効に戻す場合は `pvesm set local --content <元の値>`。
