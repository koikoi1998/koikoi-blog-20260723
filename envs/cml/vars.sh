# CML（Cisco Modeling Labs）の VM の設定値（create-cml.sh / destroy-cml.sh が読み込む）
# ===== 環境に合わせて変更する値 =====
DISK_STORAGE=local-lvm                 # VM のディスクを置くストレージ
ISO_STORAGE=local                      # refplat の ISO を置いたストレージ
ISO_DIR=/var/lib/vz/template/iso       # そのストレージの ISO フォルダ
OVA_DIR=/var/lib/vz/import             # OVA をアップロードしたフォルダ
BRIDGE=vmbr0                           # 作業PC から届くブリッジ（IP は DHCP で受け取る）
CORES=6                                # 最低4
MEMORY=16384                           # MB。最低 8192
# ====================================
CML_ID=9100
CML_NAME=cml
