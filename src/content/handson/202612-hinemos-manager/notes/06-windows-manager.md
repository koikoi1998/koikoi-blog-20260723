---
title: "補足：Windows Server に Hinemos マネージャーを入れる場合"
description: "Windows 版マネージャーは公開の配布物に含まれず、サポート契約で入手するもの。Linux で行った確認作業を Windows で行うときの対応表"
kind: note
order: 6
tags: [hinemos, windows]
pubDate: 2026-12-30
---

> 実施中に浮かんだ疑問：Windows Server に Hinemos を入れる環境もあると思う。必要なパッケージは「役割と機能の追加」で入れるのか、インストーラーに含まれているのか。今回 Tera Term で行った操作は、Windows ではどの操作に当たるのか。

## 結論

- **Windows 版のマネージャーは、GitHub で公開されている配布物には含まれていません。** v7.2.0 のリリースにあるのは、Linux 用のマネージャー・Web クライアントの rpm と、Windows 用の**エージェント**（`hinemos-agent-7.2.0-1.win.zip`）だけです。Windows 版のマネージャーは、Hinemos のサポート契約（サブスクリプション）を結んだ人向けに提供されています。
- そのため、**インストーラーに何が含まれているか（Java や DB を別に入れる必要があるか）は、公開されている資料では確かめられません。** 契約すると入手できる Windows 版のマニュアルで、「必要なソフトウェア」の節を確かめます。Linux 版のように OS のパッケージを集める作業があるとは限りません。
- 少なくとも、**「役割と機能の追加」で入れるものではありません。** Hinemos が必要とするのは Java や DB などのソフトで、Windows の役割・機能には含まれないためです。
- Linux で行った確認作業は、Windows では次の操作に当たります。確認していることの中身（サービス・待ち受けポート・ファイアウォール・ログ）は同じです。

| 確かめること | Linux（このハンズオン） | Windows Server |
|---|---|---|
| 接続 | Tera Term で SSH | リモートデスクトップ（RDP） |
| サービスの状態 | `systemctl is-active hinemos_manager` | 「サービス」（`services.msc`）、PowerShell の `Get-Service *hinemos*` |
| サービスの起動・停止 | `systemctl start` / `stop` | 「サービス」の画面、`Start-Service` / `Stop-Service` |
| 待ち受けポート | `ss -ltnup` | `Get-NetTCPConnection -State Listen`、`netstat -ano` |
| ファイアウォール | `firewall-cmd --add-port` | 「セキュリティが強化された Windows Defender ファイアウォール」、`New-NetFirewallRule` |
| ログ | `/opt/hinemos/var/log/` を `grep` | インストール先の中のログのフォルダ（場所は Windows 版のマニュアルで確かめる）を開く。PowerShell の `Select-String` で検索 |
| OS の言語 | `localectl set-locale` | Windows の表示言語・システムロケール（OS を日本語版で入れるのが普通） |
| SELinux を無効にする | 必要（マニュアルの要件） | 該当なし |

## Linux 版のマニュアルに書かれている、Windows 版との違い

Linux 版のマニュアルにも、Windows 版マネージャーについての注意が少し載っています。例えば次のものです。

- エージェントの更新ファイルを置く場所が違う（Linux は `/opt/hinemos/lib/agent/`、Windows は `[Hinemosマネージャのインストール先]\lib\agent\`）
- コマンド通知を実行するユーザーに、サービスを起動したユーザー以外を指定できない
- イベントのカスタムコマンドで、マネージャーの実行ユーザーと別のユーザーを使う設定（`monitor.event.customcmd.cmd1.user`）が使えない

どれも「Linux では別のユーザーに切り替えてコマンドを実行できるが、Windows のサービスではできない」という違いです。通知でコマンドを実行する設計にするときは、Windows 版では使えない設定がないかを確かめます。

## Windows 版でも同じこと

- **ウイルス対策ソフトの除外**（マニュアル 2.2.1.7.2）：内部 DB のファイルが誤検知されることがあるので、マネージャーのインストール先をスキャンの対象から外します。Windows Server では Microsoft Defender が最初から動いているので、Linux より気にかける場面が多くなります。
- **開けるポート**（マニュアル 2.2.9）：使う番号は同じです。開ける道具が firewalld から Windows Defender ファイアウォールに変わるだけです。

## 確かめるには

GitHub の Hinemos のリリースのページ（v7.2.0）で、配布物の一覧を見ます。Windows 用のファイルは、エージェントの zip だけです。
