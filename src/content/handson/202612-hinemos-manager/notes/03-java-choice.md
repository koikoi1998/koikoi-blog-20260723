---
title: "補足：必須パッケージの「いずれか1つ」は Java の選び方"
description: "「いずれか1つ」なのは Java（OpenJDK・Amazon Corretto・HinemosJRE）だけで、vim-common と tar はどちらも必須。RHEL・Oracle Linux では OS に付いてくる OpenJDK を選ぶ"
kind: note
order: 3
tags: [hinemos, java, packages]
pubDate: 2026-12-26
---

> 実施中に浮かんだ疑問：必須パッケージは3つのうちどれかを選ぶ必要があるようだが、よく理解しないまま java-1.8.0-openjdk・vim-common・tar を選んだ。実際に導入するときは、どんな根拠で選べばよいのか。

## 結論

- **選んだ3つ（`java-1.8.0-openjdk`・`vim-common`・`tar`）で正しいです。**
- マニュアルの表（2.2.1.3）の必須パッケージの欄には5行ありますが、**「いずれか1つ」なのは、上の3行の Java だけ**です（注記 ※2）。`vim-common` と `tar` は、どちらも必ず入れます。

| 必須パッケージ | 扱い |
|---|---|
| `java-1.8.0-openjdk` | Java。この3つから1つ |
| `java-1.8.0-amazon-corretto-devel` | 〃 |
| HinemosJRE | 〃 |
| `vim-common` | 必ず入れる（Hinemos の rpm が依存先として指定しているので、無いとインストールできない） |
| `tar` | 必ず入れる（インストーラーが、同梱の PostgreSQL を tar で展開する） |

- **RHEL・Oracle Linux では、`java-1.8.0-openjdk` を選びます。** OS のリポジトリから入るので、セキュリティの修正も OS と一緒に `dnf update` で当たり、OS のサポートの範囲に入ります。
- Amazon Corretto は Amazon が配布する Java で、**Amazon Linux 2023** で使う想定のものです。HinemosJRE は Hinemos の開発元が用意する Java です。OS の Java を使えない事情があるときに選びます。

## 選ぶときの根拠

Java の選び方は、次の3つで決めます。

1. **だれが修正を出してくれるか**：OS の OpenJDK なら OS のベンダー（Oracle・Red Hat）、Corretto なら Amazon です。修正を当てる手順が、OS の更新と同じで済むものを選ぶと、運用が楽になります。
2. **版の条件を満たすか**：Hinemos 7.2 では、**OpenJDK 8u272 以降**が必要です（注記 ※5）。Oracle Linux 9 の今の版は `1.8.0.514` なので、条件を満たします。
3. **ほかのソフトと取り合いにならないか**：同じサーバーにほかの Java のソフトがある場合、別の版の Java が必要になることがあります。Java は複数の版を同時に入れられますが、どれを使うかの設定が必要になります。

推奨パッケージの `java-1.8.0-openjdk-devel` は、Java の開発用の道具（`jstack` など）です。動作には不要ですが、Hinemos が固まったときなどに、Java の中で何が起きているかを調べるのに使います。ハンズオンでは、推奨パッケージも入れています。

## ハンズオン環境で確かめる

**hinemos-mgr**

```bash
# 入っている Java のパッケージと版
rpm -q java-1.8.0-openjdk java-1.8.0-openjdk-devel
# Hinemos のマネージャーが実際に使っている java のパス
ps -o args= -C java | cut -d' ' -f1 | sort -u
```

```
java-1.8.0-openjdk-1.8.0.514.b01-1.2.0.1.el9.x86_64
java-1.8.0-openjdk-devel-1.8.0.514.b01-1.2.0.1.el9.x86_64
/usr/lib/jvm/jre-1.8.0-openjdk/bin/java
```
