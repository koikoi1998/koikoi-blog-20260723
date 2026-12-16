# ハンズオン 202612-vm-build-script の設定値（create.sh / destroy.sh が読み込む）
# ===== 環境に合わせて変更する値 =====
TEMPLATE_ID=9000                       # cloud-init テンプレートの VMID
UPLINK_BRIDGE=vmbr0                    # 外（ホームルーター）につながるブリッジ
SNIPPET_STORAGE=local                  # snippets を置くストレージ
SNIPPET_DIR=/var/lib/vz/snippets       # そのストレージの snippets フォルダ
SSH_PUBKEY_FILE=/root/lab_ed25519.pub  # VM に登録する公開鍵
CI_USER=ubuntu
CI_PASSWORD=change-me                  # コンソールログイン用。必ず変更する
# ====================================

# このハンズオン専用の値（通常は変更不要）
LAB_TAG=lab-202612-vm-build-script
ROUTER_ID=921
CLIENT_A_ID=922
CLIENT_B_ID=923
BR_A=vmbr921                           # セグメントA（192.168.10.0/24）
BR_B=vmbr922                           # セグメントB（192.168.20.0/24）
ROUTER_SNIPPET=lab-202612-vm-build-script-router.yaml
