# CML（Cisco Modeling Labs）

Cisco のルーターやスイッチを動かす仮想ラボ。cloud-init テンプレートと同じく、**ハンズオンが終わっても残す**（使わないときは停止する）。

| ファイル | 役割 |
|---|---|
| vars.sh | 設定値。ストレージ・ブリッジ・メモリは環境に合わせる |
| create-cml.sh | アップロード済みの OVA と refplat の ISO から、VM 9100 を作る |
| destroy-cml.sh | VM 9100 を完全に削除する |

前提：`cml2*.ova` を `/var/lib/vz/import/`、`refplat*.iso` を `/var/lib/vz/template/iso/` に置く（Web 画面からアップロード）。どちらも Cisco のアカウントでダウンロードするもので、再配布はできないのでリポジトリには入れない。
