# 202612-hinemos-manager 環境

ハンズオン「Hinemos マネージャーを閉じたネットワークに構築し、監視と通知の流れをつかむ」の環境。

| ファイル | 実行場所 | 役割 |
|---|---|---|
| vars.sh | ― | 設定値。環境が変わったらここだけ直す |
| create.sh | Proxmox の Shell | VM 4台（931 hinemos-mgr・932 lab-srv1・933 lab-mail・939 lab-dl）を作って起動する。何度実行してもよい |
| collect-packages.sh | ダウンロード用の VM（root） | Hinemos と依存パッケージを集め、持ち込めるローカルのリポジトリにする |
| install-manager.sh | マネージャーの VM（root） | 持ち込んだリポジトリから、オフラインで入れて起動する |
| break.sh | Proxmox の Shell | Step 6 で障害を仕込む（先に中身を読まない） |
| destroy.sh | Proxmox の Shell | 撤去し、残っていないか表示する |

## 前提

- NAT 用ブリッジ `vmbr30`（172.30.0.0/24）：`envs/proxmox-nat/setup-nat-bridge.sh`
- Oracle Linux 9 テンプレート（VMID 9010）：`envs/proxmox-template/create-template-ol9.sh`
- 作業PC の鍵の公開鍵：`/root/lab_ed25519.pub`（[VM の作成をスクリプトにする](https://koikoi-blog-20260723.vercel.app/handson/202612-vm-build-script) で作ったもの）
- ストレージ `local` で snippets が有効

| VM | IP | ゲートウェイ | メモリ |
|---|---|---|---|
| 931 hinemos-mgr | 172.30.0.10 | 無し | 4GB |
| 932 lab-srv1 | 172.30.0.21 | 無し | 1GB |
| 933 lab-mail | 172.30.0.25 | 172.30.0.1（作るときに postfix を入れるため） | 1GB |
| 939 lab-dl | 172.30.0.99 | 172.30.0.1（外に出られる） | 1GB |

## 別の環境（ESXi など）で作り直すとき

`collect-packages.sh` と `install-manager.sh` は Proxmox に依存しない。Oracle Linux 9 か RHEL 9 の VM を2台（インターネットに出られるもの・出られないもの）用意し、次の順に実行すれば、ハンズオンの Step 2 の終わりと同じ状態になる。

1. インストール先と同じ OS・同じ版の VM で `collect-packages.sh` を実行する
2. できたフォルダ（`/root/hinemos-offline`）を、マネージャーにする VM の同じ場所へ運ぶ
3. マネージャーにする VM で SELinux を無効にして再起動し、`install-manager.sh` を実行する

## 撤去

```bash
bash destroy.sh   # 最後の「確認」に何も表示されなければ完了
```

テンプレート 9010・`vmbr30`・ホスト用の鍵（`/root/.ssh/lab_hinemos`）は、シリーズの次の回でも使うので残す。
