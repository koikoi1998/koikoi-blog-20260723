# ハンズオン 202612-hinemos-network の設定値（各スクリプトが読み込む）
# ===== 環境に合わせて変更する値 =====
TEMPLATE_ID=9010                       # Oracle Linux 9 の cloud-init テンプレート
NAT_BRIDGE=vmbr30                      # 管理用：NAT 用の内部ブリッジ（envs/proxmox-nat）
NAT_GW=172.30.0.1                      # 内部ブリッジのホスト側アドレス
MON_BRIDGE=vmbr31                      # 監視用：ネットワーク機器とマネージャーだけがつながるブリッジ（setup-monitor-net.sh が作る）
MON_NET=172.31.0.0/24                  # 監視用のネットワーク（自宅の LAN・既存のブリッジと重ならないこと）
PREFIX=24
NAMESERVER=1.1.1.1                     # ダウンロード用 VM が使う DNS
SNIPPET_STORAGE=local                  # snippets を置くストレージ
SNIPPET_DIR=/var/lib/vz/snippets       # そのストレージの snippets フォルダ
SSH_PUBKEY_FILE=/root/lab_ed25519.pub  # 作業PC の鍵（Tera Term で使う）の公開鍵
CI_USER=labadmin
CI_PASSWORD=change-me                  # コンソールログイン用。必ず変更する
CML_ID=9100                            # CML の VM（envs/cml）
# ====================================

# このハンズオン専用の値（通常は変更不要）
LAB_TAG=lab-202612-hinemos-network
HOST_KEY=/root/.ssh/lab_hinemos        # ホストから VM を操作するための鍵（前回と同じ。無ければ create.sh が作る）
KEYS_FILE=/root/lab_hinemos_network_keys.pub   # VM に登録する公開鍵（作業PC の鍵＋ホストの鍵）
VENDOR_SNIPPET=lab-hinemos-network-mgr-vendor.yaml
REPO_TAR=/root/hinemos-offline-network.tar     # lab-dl で集めたリポジトリを、ホストに持ち出したもの
RAW_URL=https://raw.githubusercontent.com/koikoi1998/koikoi-blog-20260723/main/envs/202612-hinemos-network

# マネージャーは NIC を2つ持つ。net0 = 管理用（vmbr30。Web 画面・SSH）、net1 = 監視用（vmbr31。機器との SNMP・Syslog）
MGR_ID=951; MGR_NAME=hinemos-mgr; MGR_IP=172.30.0.40; MGR_MON_IP=172.31.0.40; MGR_MEM=4096; MGR_CORES=2
DL_ID=959;  DL_NAME=lab-dl;       DL_IP=172.30.0.49;  DL_MEM=1024; DL_CORES=1
ALL_IDS="$MGR_ID $DL_ID"
