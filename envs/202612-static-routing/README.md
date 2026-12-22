# 202612-static-routing 環境

ハンズオン「サブネット設計とスタティックルート」用のラボ。CML（`envs/cml/`）の Web 画面で Import する。

| ファイル | 役割 |
|---|---|
| static-basics.yaml | Step 1〜4 で使う。IF の IP アドレスだけ設定済みで、経路は無い |
| static-trouble.yaml | Step 5 で使う。問題が3つ入っている（答えになるので、先に中身を読まない） |

ルーター3台＋PC 2台。2つのラボを同時に起動すると機器が6台になり、CML-Free の上限（5台）を超えるので、片方を Stop してから起動する。撤去は Stop → Wipe → Delete。
