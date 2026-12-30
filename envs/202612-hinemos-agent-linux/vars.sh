# ハンズオン 202612-hinemos-agent-linux の設定値（create.sh / setup-manager.sh / destroy.sh / break.sh が読み込む）
# ===== 環境に合わせて変更する値 =====
TEMPLATE_ID=9010                       # Oracle Linux 9 の cloud-init テンプレート
NAT_BRIDGE=vmbr30                      # NAT 用の内部ブリッジ（envs/proxmox-nat）
NAT_GW=172.30.0.1                      # 内部ブリッジのホスト側アドレス
PREFIX=24
NAMESERVER=1.1.1.1                     # ダウンロード用 VM が使う DNS
SNIPPET_STORAGE=local                  # snippets を置くストレージ
SNIPPET_DIR=/var/lib/vz/snippets       # そのストレージの snippets フォルダ
SSH_PUBKEY_FILE=/root/lab_ed25519.pub  # 作業PC の鍵（Tera Term で使う）の公開鍵
CI_USER=labadmin
CI_PASSWORD=change-me                  # コンソールログイン用。必ず変更する
# ====================================

# このハンズオン専用の値（通常は変更不要）
LAB_TAG=lab-202612-hinemos-agent-linux
HOST_KEY=/root/.ssh/lab_hinemos        # ホストから VM を操作するための鍵（前回と同じ。無ければ create.sh が作る）
KEYS_FILE=/root/lab_hinemos_agent_keys.pub   # VM に登録する公開鍵（作業PC の鍵＋ホストの鍵）
VENDOR_SNIPPET=lab-hinemos-agent-mgr-vendor.yaml
REPO_TAR=/root/hinemos-offline-agent.tar     # lab-dl で集めたリポジトリを、ホストに持ち出したもの
RAW_URL=https://raw.githubusercontent.com/koikoi1998/koikoi-blog-20260723/main/envs/202612-hinemos-agent-linux

MGR_ID=941;  MGR_NAME=hinemos-mgr; MGR_IP=172.30.0.40; MGR_MEM=4096; MGR_CORES=2
SRV1_ID=942; SRV1_NAME=lab-srv1;   SRV1_IP=172.30.0.41; SRV1_MEM=1536; SRV1_CORES=1
SRV2_ID=943; SRV2_NAME=lab-srv2;   SRV2_IP=172.30.0.42; SRV2_MEM=1536; SRV2_CORES=1
DL_ID=949;   DL_NAME=lab-dl;       DL_IP=172.30.0.49;  DL_MEM=1024;  DL_CORES=1
ALL_IDS="$MGR_ID $SRV1_ID $SRV2_ID $DL_ID"
