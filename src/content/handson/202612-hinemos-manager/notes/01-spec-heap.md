---
title: "補足：スペック表の「ネットワークコントローラ」と、JVM のヒープサイズ"
description: "ネットワークコントローラは NIC のこと。Hinemos は Java で動き、Java が使うメモリの上限（ヒープ）は hinemos.cfg で決まる。監視台数が増えたら上げる"
kind: note
order: 1
tags: [hinemos, java, jvm, sizing]
pubDate: 2026-12-26
---

> 実施中に浮かんだ疑問：マニュアルのスペック表にある「ネットワークコントローラ」とは何か。また、監視台数が100台以上のときは JVM のヒープサイズを大きくする必要があるとあるが、JVM やヒープサイズとは何か。

## 結論

- **ネットワークコントローラは NIC（ネットワークカード）のことです。** 「1個以上」は、ネットワークにつながっていればよい、という意味です。VM なら仮想 NIC が1つあれば満たします。
- **JVM（Java 仮想マシン）は、Java で書かれたプログラムを動かす土台です。** Hinemos のマネージャーと Web クライアントは Java のプログラムなので、どちらも JVM の上で動いています（`ps` で見ると `java` という名前のプロセス）。
- **ヒープは、JVM がプログラムのデータを置くメモリの領域です。** 上限は起動時に決まり、サーバーのメモリが余っていても、上限を超えては使えません。マネージャーの初期値は **512MB** です。
- 監視台数が増えると、マネージャーが持つデータ（ノード・監視の結果・イベント）が増えてヒープが足りなくなります。足りなくなると、遅くなったり、`OutOfMemoryError` で止まったりします。マニュアルでは、**100台以上なら 1024MB か 2048MB** にするよう勧めています（2.5.2.2）。
- 変える場所は **`/opt/hinemos/hinemos.cfg`** の `JVM_HEAP_OPTS` です。規模ごとの設定があらかじめ書かれていて、コメント（`#`）の付け外しで切り替えます。変更後は、マネージャーの再起動が必要です。

## ヒープとサーバーのメモリの関係

スペック表の「メモリ 1GB 以上（100台未満）」「1.5GB 以上（100台以上）」は、**ヒープに OS や DB（PostgreSQL）の分を足した量**です。ヒープを 2048MB にするなら、サーバーのメモリもそれ以上に増やす必要があります。

| 規模（hinemos.cfg のコメント） | ヒープ（-Xmx） |
|---|---|
| micro systems（初期値） | 512MB |
| small systems | 1024MB |
| medium systems | 2048MB |
| large systems | 3072MB |

Web クライアントにも、同じようにヒープの設定があります（`/opt/hinemos_web/hinemos_web.cfg`、初期値 256MB）。同じサーバーに入れる場合、マニュアルでは「マネージャーの推奨メモリ＋512MB」としています（2.2.2.1）。

## ハンズオン環境で確かめる

Step 2 の後に、hinemos-mgr で次を実行します。

**hinemos-mgr**

```bash
# 今のヒープの設定（コメントになっていない行が有効）
grep JVM_HEAP_OPTS /opt/hinemos/hinemos.cfg
# Java のプロセスが実際に使っているメモリ（RSS、KB 単位）
ps -o rss=,args= -C java | cut -c1-80
```

```
export JVM_HEAP_OPTS="-Xms512m -Xmx512m -XX:NewSize=160m -XX:MaxNewSize=160m -Xss256k"
#export JVM_HEAP_OPTS="-Xms1024m -Xmx1024m -XX:NewSize=320m -XX:MaxNewSize=320m -Xss512k"
#export JVM_HEAP_OPTS="-Xms2048m -Xmx2048m -XX:NewSize=640m -XX:MaxNewSize=640m -Xss1024k"
#export JVM_HEAP_OPTS="-Xms3072m -Xmx3072m -XX:NewSize=960m -XX:MaxNewSize=960m -Xss1536k"
586756 /usr/lib/jvm/jre-1.8.0-openjdk/bin/java -Djdk.xml.entityExpansionLimit=0 ...
200076 /usr/lib/jvm/jre-1.8.0-openjdk/bin/java -Dlog4j.configurationFile=/opt/hinemos_web/...
```

`-Xmx512m` がヒープの上限です。マネージャーのプロセス全体は約580MB で、ヒープの上限より少し大きくなります。JVM は、ヒープのほかにも自分の動作用のメモリを使うためです。

## 設計のときに決めること

- 監視台数と、将来の増え方から、`JVM_HEAP_OPTS` をどの規模にするか
- それに合わせたサーバーのメモリ（ヒープ＋ OS ＋ DB ＋ Web クライアント）
- ヒープが足りなくなりそうなことに、どう気づくか。Hinemos には、マネージャー自身のヒープの空きを確かめる「セルフチェック」の機能があります（Hinemos プロパティ `selfcheck.monitoring.jvm.freeheap.threshold`、初期値 32MB）
