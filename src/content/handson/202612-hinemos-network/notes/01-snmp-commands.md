---
title: "補足：Cisco IOS の snmp-server コマンドと、アクセスリストの組み合わせ方"
description: "SNMPv3 のグループ・ユーザー・トラップの送り先・送信元の各コマンドが何を決めているか。アクセスリストはどこに付け、何を絞るのか。v2c が拒否されたセキュアモードの意味"
kind: note
order: 1
tags: [cisco, snmp, snmpv3, acl, hinemos]
pubDate: 2026-12-31
---

> 実施中に浮かんだ疑問：`snmp-server community hinemos-ro RO 10` が `%Error:Insecure configurations are not permitted in secure mode.` で拒否された。`snmp-server` は初めて使うコマンドなので、それぞれの意味を知りたい。アクセスリストは、いつも SNMP とセットで使うものなのか。

## 結論

- **拒否されたのは、SNMPv1・v2c（コミュニティ名だけで読める方式）が「安全でない設定」とされたからです。** 新しい IOS XE は、初期状態が「セキュアモード」で、Telnet・HTTP・SNMPv1/v2c などを受け付けません。代わりに、認証と暗号化のある **SNMPv3** を使います。`system mode insecure` で許可することもできますが、Cisco は勧めておらず、後の版で無くなる予定です。
- SNMP の設定は、**4つのことを決めるコマンドの組み合わせ**です。

| 決めること | コマンド（今回の設定） |
|---|---|
| 誰が問い合わせてよいか（相手の IP） | `access-list 10 permit 172.31.0.40` |
| どの強さの認証・暗号化を求め、どの相手に許すか | `snmp-server group HINEMOS-GRP v3 priv access 10` |
| 問い合わせに使うユーザーとパスワード | `snmp-server user hinemos HINEMOS-GRP v3 auth sha … priv aes 128 …` |
| トラップを、どこへ、どのユーザーとして、何を、どの IP から送るか | `snmp-server host …`・`snmp-server enable traps …`・`snmp-server trap-source …` |

- **アクセスリストは「問い合わせを受ける側」の絞り込みで、SNMP とセットで付けるのが基本です。** パスワードが漏れても、決めた相手（マネージャー）以外からは読めなくなります。ただし必須ではなく、トラップや Syslog（機器から送る側）には効きません。
- **アクセスリストに書くのは、マネージャーが「問い合わせに使う」IP です。** NIC が2つあるマネージャーなら、監視用の NIC のアドレスです（Step 5 の R1 の障害は、ここを管理用の IP にしていた）。

## 各コマンドの意味

### `access-list 10 permit 172.31.0.40`

番号 10 の**標準アクセスリスト**に、「172.31.0.40 は許可」と1行書きます。標準アクセスリスト（番号 1〜99）は、**送信元の IP だけ**を見ます。最後には、書かれていない「それ以外はすべて拒否」が付いています。

これだけでは、まだ何も絞りません。アクセスリストは「条件の一覧」で、**どこかに付けたときに初めて効きます**。インターフェースに付ければ通る通信を、SNMP に付ければ問い合わせてよい相手を絞ります。

### `snmp-server group HINEMOS-GRP v3 priv access 10`

SNMPv3 の**グループ**を作ります。グループは、「このグループのユーザーには、どの強さを求め、何を見せ、誰に許すか」をまとめたものです。

| 部分 | 意味 |
|---|---|
| `HINEMOS-GRP` | グループの名前（自分で決める） |
| `v3` | SNMPv3 のグループ |
| `priv` | 認証と暗号化の両方を求める。ほかに `auth`（認証だけ）、`noauth`（どちらも無し）がある。Hinemos の「セキュリティレベル」の `auth_priv`・`auth_nopriv`・`noauth_nopriv` に対応する |
| `access 10` | アクセスリスト 10 で許した相手だけに、このグループを使わせる |

見せる範囲（`read` のビュー）を書かないと、初期のビュー（ほぼすべての情報。SNMP の管理用の一部を除く）が見えます。書き込み（`write`）は書かない限り許されないので、**読み取り専用**になります。

### `snmp-server user hinemos HINEMOS-GRP v3 auth sha hinemos-auth-26 priv aes 128 hinemos-priv-26`

グループに入る**ユーザー**を作ります。

| 部分 | 意味 |
|---|---|
| `hinemos` | ユーザー名。Hinemos のノードの「ユーザ名」と同じにする |
| `HINEMOS-GRP` | 入るグループ |
| `auth sha hinemos-auth-26` | 認証の方式（SHA）とパスワード。パスワードそのものは送らず、パケットに「パスワードを知っている証拠」（ハッシュ）を付ける。中身の書き換えも見破れる |
| `priv aes 128 hinemos-priv-26` | 暗号化の方式（AES 128 ビット）とパスワード。パケットの中身（取った値）を暗号化する |

このユーザーの行は、`show running-config` には出ません。パスワードを直接残さず、機器の ID（エンジン ID）と組み合わせた鍵にして保存するためです。確かめるときは `show snmp user` を使います。認証に MD5、暗号化に DES を使う設定は、古い方式としてセキュアモードで拒否されます。

### `snmp-server host 172.31.0.40 version 3 priv hinemos`

**トラップの送り先**です。172.31.0.40 に、SNMPv3・認証と暗号化あり（`priv`）で、ユーザー `hinemos` として送ります。受け取る Hinemos の側は、同じユーザー名・パスワード・方式を Hinemos プロパティ（`monitor.snmptrap.v3.*`）に書いておかないと、トラップを読めません。

Hinemos プロパティに書けるユーザーは1組だけです。**トラップを送るすべての機器で、同じユーザー名とパスワードにそろえる**必要があります。

### `snmp-server enable traps snmp linkdown linkup`

**どのトラップを送るか**です。送り先を書いても、これが無いと何も送りません。今回は、インターフェースの down と up だけを送ります。`snmp-server enable traps` とだけ書くと、機器が送れるトラップをすべて送るので、本番では送るものを選びます。

### `snmp-server trap-source Ethernet0/0`

**トラップの送信元の IP** を、Ethernet0/0 のアドレス（172.31.0.11）に固定します。Hinemos は送信元の IP でノードを探すので、ノードに登録した IP と同じにしておきます。Syslog の `logging source-interface` も同じ役割です。

## アクセスリストと組み合わせるかどうか

| 組み合わせ | 効くこと | 現場では |
|---|---|---|
| SNMP の問い合わせ（`group … access 10`、v2c なら `community … RO 10`） | 決めた相手以外からの問い合わせを、黙って捨てる | **付けるのが基本。** パスワードやコミュニティ名が漏れても、監視サーバー以外からは読めない |
| トラップ・Syslog の送り先 | （効かない。送る側なので、送り先を書いた相手にだけ送る） | 送り先を書くだけ |
| インターフェース（`ip access-group`） | そのインターフェースを通るすべての通信 | SNMP だけを絞りたいときは使わない（ほかの通信まで止まる） |

アクセスリストで捨てられた問い合わせには、機器は返事をしません。マネージャーからは `Timeout` に見え、パスワードの間違い（`Authentication failure` と返事がある）と見分けられます。

## 確かめるには

R1 で次を実行すると、アクセスリストに当たった回数が増えていくのが見えます（Hinemos が1分ごとに問い合わせているため）。

```
! アクセスリスト 10 と、当たった回数（matches）
show access-lists 10
! SNMPv3 のグループと、付けたアクセスリスト
show snmp group
```

```
Standard IP access list 10
    10 permit 172.31.0.40 (25 matches)
groupname: HINEMOS-GRP                      security model:v3 priv
contextname: <no context specified>         storage-type: nonvolatile
readview : v1default                        writeview: <no writeview specified>
notifyview: *tv.FFFFFFFF.FFFFFFFF.FFFFFFFF.F
row status: active      access-list: 10
```

`writeview` が無いので読み取り専用、`readview` は初期の `v1default` です。`notifyview`（トラップで送ってよい範囲）は、`snmp-server host` を書いたときに機器が自動で付けます。
