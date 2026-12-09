# ハンズオン 202612-linux-router-basics の設定値（create.sh / destroy.sh が読み込む）
# ===== 自宅環境に合わせて変更する値 =====
TEMPLATE_ID=9000                       # proxmox-template で作ったテンプレート
UPLINK_BRIDGE=vmbr0                    # 外（ホームルーター）につながるブリッジ
SSH_PUBKEY_FILE=/root/lab_ed25519.pub  # 作業PCで作った公開鍵を貼り付けたファイル
CI_USER=ubuntu
CI_PASSWORD=change-me                  # コンソールログイン用。必ず変更する
# =======================================

# このハンズオン専用の値（通常は変更不要）
LAB_TAG=lab-202612-linux-router-basics
ROUTER_ID=911
CLIENT_A_ID=912
CLIENT_B_ID=913
BR_A=vmbr911                           # セグメントA 用の内部ブリッジ（物理NICなし）
BR_B=vmbr912                           # セグメントB 用の内部ブリッジ（物理NICなし）
