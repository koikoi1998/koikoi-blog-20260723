# ハンズオン 202612-hinemos-manager の設定値（create.sh / destroy.sh / break.sh が読み込む）
# ===== 環境に合わせて変更する値 =====
TEMPLATE_ID=9010                       # Oracle Linux 9 の cloud-init テンプレート
NAT_BRIDGE=vmbr30                       # NAT 用の内部ブリッジ（envs/proxmox-nat）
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
LAB_TAG=lab-202612-hinemos-manager
HOST_KEY=/root/.ssh/lab_hinemos        # ホストから VM を操作するための鍵（無ければ create.sh が作る）
KEYS_FILE=/root/lab_hinemos_keys.pub   # VM に登録する公開鍵（作業PC の鍵＋ホストの鍵）
VENDOR_SNIPPET=lab-hinemos-manager-vendor.yaml
MAIL_SNIPPET=lab-hinemos-mail-vendor.yaml
MAIL_DOMAIN=lab.example                # lab-mail が自分あてとして受け取るドメイン（labadmin@lab.example）

MGR_ID=931;  MGR_NAME=hinemos-mgr; MGR_IP=172.30.0.10; MGR_MEM=4096; MGR_CORES=2
SRV_ID=932;  SRV_NAME=lab-srv1;    SRV_IP=172.30.0.21; SRV_MEM=1024; SRV_CORES=1
MAIL_ID=933; MAIL_NAME=lab-mail;   MAIL_IP=172.30.0.25; MAIL_MEM=1024; MAIL_CORES=1   # 社内のメールサーバーの代わり
DL_ID=939;   DL_NAME=lab-dl;       DL_IP=172.30.0.99;  DL_MEM=1024;  DL_CORES=1
ALL_IDS="$MGR_ID $SRV_ID $MAIL_ID $DL_ID"
