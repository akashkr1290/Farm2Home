#!/usr/bin/env bash
# One-time preparation of a fresh Ubuntu 22.04/24.04 server (run as root).
# Installs Docker, firewall, fail2ban, automatic security updates and a swap file.
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "Run as root: sudo $0"; exit 1; }

apt-get update
apt-get install -y ca-certificates curl gnupg ufw fail2ban unattended-upgrades git make openssl

# Docker Engine + compose plugin (official repository)
install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" \
  > /etc/apt/sources.list.d/docker.list
apt-get update
apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
systemctl enable --now docker

# Firewall: only SSH, HTTP, HTTPS
ufw default deny incoming
ufw default allow outgoing
ufw allow OpenSSH
ufw allow 80/tcp
ufw allow 443/tcp
ufw --force enable

# Brute-force protection for SSH
systemctl enable --now fail2ban

# Automatic security updates
dpkg-reconfigure -f noninteractive unattended-upgrades

# 2 GB swap for small VMs
if ! swapon --show | grep -q /swapfile; then
  fallocate -l 2G /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile
  echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi

echo "Server ready. Next: clone the repo, run 'make secrets', edit .env, then 'make up' and 'make ssl'."
