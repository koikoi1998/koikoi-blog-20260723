# 202612-stp-etherchannel 環境

ハンズオン「STPとEtherChannel」用のラボ。CML（`envs/cml/`）の Web 画面で Import する。

| ファイル | 役割 |
|---|---|
| stp-basics.yaml | Step 1〜4 で使う。VLAN とトランクは設定済み |
| stp-trouble.yaml | Step 5 で使う。問題が3つ入っている（答えになるので、先に中身を読まない） |

スイッチを3台使うので、CML-Free の上限（機器5台）では**2つのラボを同時に起動できない**。片方を Stop してからもう片方を Start する。撤去は Stop → Wipe → Delete。
