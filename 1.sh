#!/bin/bash

# Zerossl 证书自动申请脚本（Ubuntu/Debian）
# 功能：自动安装依赖 → 临时关闭 Nginx/Apache → Zerossl 证书申请 → 安装证书

echo "=== Zerossl SSL 证书自动申请脚本 ==="

# 检查 root 权限
if [ "$(id -u)" != "0" ]; then
   echo "[错误] 请用 root 用户执行该脚本"
   exit 1
fi

# 自动安装依赖
for pkg in curl socat; do
    if ! command -v $pkg &> /dev/null; then
        echo "[+] 检测到 $pkg 未安装，正在安装..."
        apt update
        apt install -y $pkg
    fi
done

# 检查并安装 acme.sh
if ! command -v acme.sh &> /dev/null; then
    echo "[+] 正在安装 acme.sh..."
    curl https://get.acme.sh | sh
    source ~/.bashrc
    export PATH=~/.acme.sh:$PATH
fi

# 检测并停止 Nginx/Apache
stop_service_if_running() {
    if systemctl is-active --quiet "$1"; then
        echo "[+] 检测到 $1 正在运行，正在临时停止..."
        systemctl stop "$1"
        STOPPED_SERVICES+=("$1")
    fi
}

STOPPED_SERVICES=()
stop_service_if_running nginx
stop_service_if_running apache2

# 输入域名和邮箱
read -p "请输入要申请证书的域名: " domain
read -p "请输入用于注册 Zerossl 的邮箱: " email

# 设置 Zerossl 为默认 CA
acme.sh --set-default-ca --server zerossl

# 申请证书
acme.sh --issue -d "$domain" --standalone -m "$email"
if [ $? -ne 0 ]; then
    echo "[错误] 证书申请失败，请检查域名解析是否正确"
    # 恢复服务
    for srv in "${STOPPED_SERVICES[@]}"; do
        echo "[+] 正在恢复 $srv ..."
        systemctl start "$srv"
    done
    exit 1
fi

# 安装证书
CERT_PATH="/etc/ssl/$domain"
mkdir -p $CERT_PATH
acme.sh --install-cert -d "$domain" \
    --key-file       "$CERT_PATH/key.pem"  \
    --fullchain-file "$CERT_PATH/fullchain.pem"

echo "=== 证书申请完成 ==="
echo "证书路径：$CERT_PATH"

# 恢复服务
for srv in "${STOPPED_SERVICES[@]}"; do
    echo "[+] 正在恢复 $srv ..."
    systemctl start "$srv"
done

echo "=== 所有步骤执行完成 ==="
