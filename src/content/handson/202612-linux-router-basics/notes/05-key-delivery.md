---
title: "補足：作業PC で作った鍵で、Proxmox 上の VM に SSH できる理由"
description: "公開鍵が作業PC → Proxmox ホスト → VM の設定 → cloud-init → authorized_keys と運ばれる流れ"
kind: note
order: 5
tags: [ssh, cloud-init, proxmox]
pubDate: 2026-12-13
---

> 実施メモ（2026-12-13）より：作業PC で秘密鍵と公開鍵を作り、公開鍵を Proxmox サーバー上に置いたところまでは覚えている。なぜ Proxmox 上で作った lab-router に、その鍵で SSH 接続できるのか。

## 結論

- Proxmox ホストに置いた公開鍵は、**VM に届けるための「預け先」**です。create.sh がその公開鍵を VM の設定に登録し、VM の初回起動時に cloud-init が VM の中の `/home/ubuntu/.ssh/authorized_keys` に書き込みます。
- SSH で接続するとき、VM は authorized_keys にある公開鍵で、作業PC の秘密鍵が作った署名を確かめます（仕組みは[補足：準備で使ったコマンド](/handson/202612-linux-router-basics/notes/01-setup-commands)）。**秘密鍵は作業PC から一度も出ていません**。Proxmox ホストも秘密鍵を知りません。
- 3台とも同じ公開鍵を受け取っているので、同じ秘密鍵で3台すべてに入れます。

## 公開鍵が運ばれる流れ

```mermaid
flowchart TD
  PC["作業PC<br>ssh-keygen で鍵ペアを作る<br>秘密鍵 lab_ed25519 はここに残る"] -->|公開鍵の1行をコピー＆貼り付け| H["Proxmox ホスト<br>/root/lab_ed25519.pub"]
  H -->|"create.sh の qm set --sshkeys"| C["VM の設定ファイル<br>/etc/pve/qemu-server/911.conf の sshkeys 行"]
  C -->|VM の起動時に Proxmox が生成| D["cloud-init ドライブ（ide2）<br>user-data の ssh_authorized_keys"]
  D -->|初回起動時に cloud-init が読む| V["VM の中<br>/home/ubuntu/.ssh/authorized_keys"]
```

1. **作業PC**：`ssh-keygen` で鍵ペアを作りました。秘密鍵はここに残り、公開鍵の中身（1行の文字列）だけをコピーしました。
2. **Proxmox ホスト**：`cat > /root/lab_ed25519.pub` で、その1行をファイルにしました。ここまでは「ただのテキストファイル」です。
3. **VM の設定**：create.sh の中の `qm set ... --sshkeys "$SSH_PUBKEY_FILE"` が、ファイルの中身を VM の設定（Web 画面の「Cloud-Init」タブの「SSH 公開鍵」）に登録しました。
4. **cloud-init ドライブ**：VM を起動すると、Proxmox は VM の設定から、ユーザー名・パスワード・SSH 公開鍵・IP アドレスなどを書いた小さなディスク（`ide2` の CD-ROM）を作って VM に挿します。
5. **VM の中**：VM の初回起動時に cloud-init がこのディスクを読み、`ubuntu` ユーザーを作って、authorized_keys に公開鍵を書き込みます。

この流れは、Windows の展開で応答ファイル（unattend.xml）に管理者パスワードやドメイン参加の情報を書いておき、セットアップ時に読ませるのと同じです。「テンプレートは共通、個別の情報は作るときに外から渡す」という考え方です。

## ハンズオン環境で確かめるには

次にこのハンズオンを作り直したときに確かめられます。

**Proxmox の Shell**

```bash
# VM の設定に登録された公開鍵（URL エンコードされている）
qm config 911 | grep sshkeys
# cloud-init ドライブに入る user-data の中身（ssh_authorized_keys に公開鍵がある）
qm cloudinit dump 911 user
```

**lab-router**

```bash
# cloud-init が書き込んだ公開鍵（作業PC の lab_ed25519.pub と同じ1行）
cat ~/.ssh/authorized_keys
```
