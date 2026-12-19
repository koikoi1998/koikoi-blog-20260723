# ハンズオン 202612-vlan-trunk の設定値（create.sh / break.sh / destroy.sh が読み込む）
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
LAB_TAG=lab-202612-vlan-trunk
ROUTER_ID=931
CLIENT_A_ID=932
CLIENT_B_ID=933
BR_LAN=vmbr931                         # VLAN を扱えるブリッジ（業務用のスイッチ役）
BR_MGMT=vmbr932                        # 管理用のスイッチ役（SSH 専用、VLAN なし）
# 業務用 NIC の MAC アドレス。キャプチャで見分けやすいように固定する（31=ルーター 32=A 33=B）
ROUTER_MAC=02:00:00:09:31:01
CLIENT_A_MAC=02:00:00:09:32:01
CLIENT_B_MAC=02:00:00:09:33:01
NET_SNIPPET=$LAB_TAG-router-network.yaml
VENDOR_SNIPPET=$LAB_TAG-router-vendor.yaml
