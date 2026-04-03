#!/bin/bash

# Zerossl SSL 证书自动申请脚本（全系统通用）
# 支持：CentOS 7/8/9 | Ubuntu | Debian
# 功能：自动安装依赖 → 关闭Web服务 → 申请证书 → 安装 → 自动恢复

echo "========================================="
echo "=== Zerossl SSL 证书一键申请脚本（通用版） ==="
echo "========================================="

# 1. 检查 root 权限
if [ "$(id -u)" != "0" ]; then
   echo -e "\033[31m[错误] 请用 root 用户执行（sudo -i 切换）\033[0m"
   exit 1
fi

# 2. 自动识别系统 & 定义变量
if [ -f /etc/redhat-release ]; then
    OS="centos"
    PKG_MANAGER="yum"
else
    OS="debian"
    PKG_MANAGER="apt"
fi

STOPPED_SERVICES=()
ACME_SH_PATH="$HOME/.acme.sh/acme.sh"

# 3. 安装依赖（自动适配系统）
echo -e "\033[32m[1/5] 安装依赖包...\033[0m"
if [ "$OS" = "centos" ]; then
    $PKG_MANAGER update -y > /dev/null 2>&1
    for pkg in curl socat; do
        if ! command -v $pkg &> /dev/null; then
            $PKG_MANAGER install -y $pkg > /dev/null 2>&1
        fi
    done
else
    $PKG_MANAGER update > /dev/null 2>&1
    for pkg in curl socat; do
        if ! command -v $pkg &> /dev/null; then
            $PKG_MANAGER install -y $pkg > /dev/null 2>&1
        fi
    done
fi

# 4. 安装 acme.sh
if [ ! -f "$ACME_SH_PATH" ]; then
    echo "[+] 安装 acme.sh 工具..."
    curl -s https://get.acme.sh | sh > /dev/null 2>&1
    chmod +x "$ACME_SH_PATH"
fi

# 5. 停止 Nginx/Apache 释放 80 端口
echo -e "\033[32m[2/5] 停止Web服务释放80端口...\033[0m"
stop_service_if_running() {
    if systemctl is-active --quiet "$1" 2>/dev/null; then
        echo "[+] 停止服务：$1"
        systemctl stop "$1"
        STOPPED_SERVICES+=("$1")
    fi
}
stop_service_if_running nginx
stop_service_if_running apache2
stop_service_if_running httpd  # CentOS Apache 服务名

# 6. 输入信息
echo -e "\033[32m[3/5] 配置证书信息...\033[0m"
read -p "请输入域名（如：abc.com）: " domain
read -p "请输入邮箱（用于证书通知）: " email

if [ -z "$domain" ] || [ -z "$email" ]; then
    echo -e "\033[31m[错误] 域名和邮箱不能为空！\033[0m"
    for srv in "${STOPPED_SERVICES[@]}"; do systemctl start "$srv"; done
    exit 1
fi

# 7. 申请证书
echo -e "\033[32m[4/5] 申请 Zerossl 证书...\033[0m"
"$ACME_SH_PATH" --set-default-ca --server zerossl > /dev/null 2>&1
"$ACME_SH_PATH" --issue -d "$domain" --standalone -m "$email" --force

if [ $? -ne 0 ]; then
    echo -e "\033[31m[错误] 证书申请失败！\033[0m"
    echo "排查：1.域名已解析本机 2.80端口开放 3.防火墙放行80端口"
    for srv in "${STOPPED_SERVICES[@]}"; do
        echo "[+] 恢复服务：$srv"
        systemctl start "$srv"
    done
    exit 1
fi

# 8. 安装证书
echo -e "\033[32m[5/5] 安装证书到系统目录...\033[0m"
CERT_PATH="/etc/ssl/$domain"
mkdir -p "$CERT_PATH"

"$ACME_SH_PATH" --install-cert -d "$domain" \
    --key-file       "$CERT_PATH/key.pem" \
    --fullchain-file "$CERT_PATH/fullchain.pem" \
    --key-file-mode 600 \
    --fullchain-file-mode 644

# 9. 恢复服务
echo "[+] 恢复Web服务..."
for srv in "${STOPPED_SERVICES[@]}"; do
    systemctl start "$srv"
done

# 10. 完成
echo -e "\033[32m=========================================\033[0m"
echo -e "\033[32m✅ 证书申请安装完成！\033[0m"
echo "📄 证书路径：$CERT_PATH"
echo "🔑 私钥：$CERT_PATH/key.pem"
echo "🔗 全链证书：$CERT_PATH/fullchain.pem"
echo -e "\033[32m=========================================\033[0m"
