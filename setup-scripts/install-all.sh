#!/bin/bash

set -e

PROM_VERSION="3.9.1"
NODE_EXPORTER_VERSION="1.10.2"
POSTGRES_EXPORTER_VERSION="0.18.0"
MYSQLD_EXPORTER_VERSION="0.18.0"
GRAFANA_VERSION="12.3.1"

# Root check (must run as sudo)
if [ "$EUID" -ne 0 ]; then
  echo "[ERROR] Run as root (use sudo)"
  exit 1
fi

echo "Starting Monitoring Stack Installation"

# System update + prereqs
apt update && apt upgrade -y
apt install -y wget curl vim net-tools gnupg lsb-release


# Install Node Exporter

echo "Installing Node Exporter v$NODE_EXPORTER_VERSION..."
useradd --no-create-home --shell /bin/false node_exporter 2>/dev/null || true
cd /tmp
wget -q https://github.com/prometheus/node_exporter/releases/download/v${NODE_EXPORTER_VERSION}/node_exporter-${NODE_EXPORTER_VERSION}.linux-amd64.tar.gz
tar xzf node_exporter-${NODE_EXPORTER_VERSION}.linux-amd64.tar.gz
cp node_exporter-${NODE_EXPORTER_VERSION}.linux-amd64/node_exporter /usr/local/bin/
chown node_exporter:node_exporter /usr/local/bin/node_exporter

cat <<EOF >/etc/systemd/system/node_exporter.service
[Unit]
Description=Node Exporter (OS metrics)
After=network-online.target
Wants=network-online.target

[Service]
User=node_exporter
ExecStart=/usr/local/bin/node_exporter

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now node_exporter
echo "Node Exporter installed"


# Install PostgreSQL and PostgreSQL Exporter

echo "Installing PostgreSQL..."
apt install -y postgresql postgresql-contrib
systemctl enable --now postgresql

POSTGRES_PW="StrongPassword123!"
sudo -u postgres psql -c "CREATE USER postgres_exporter WITH PASSWORD '$POSTGRES_PW';" 2>/dev/null || true
sudo -u postgres psql -c "GRANT pg_monitor TO postgres_exporter;"

echo "Installing PostgreSQL Exporter v$POSTGRES_EXPORTER_VERSION..."
useradd --no-create-home --shell /bin/false postgres_exporter 2>/dev/null || true
wget -q https://github.com/prometheus-community/postgres_exporter/releases/download/v${POSTGRES_EXPORTER_VERSION}/postgres_exporter-${POSTGRES_EXPORTER_VERSION}.linux-amd64.tar.gz
tar xzf postgres_exporter-${POSTGRES_EXPORTER_VERSION}.linux-amd64.tar.gz
cp postgres_exporter-${POSTGRES_EXPORTER_VERSION}.linux-amd64/postgres_exporter /usr/local/bin/

cat <<EOF >/etc/default/postgres_exporter
DATA_SOURCE_NAME="postgresql://postgres_exporter:$POSTGRES_PW@localhost:5432/postgres?sslmode=disable"
EOF

cat <<EOF >/etc/systemd/system/postgres_exporter.service
[Unit]
Description=PostgreSQL Exporter (DB metrics)
After=network-online.target
Wants=network-online.target

[Service]
User=postgres_exporter
EnvironmentFile=/etc/default/postgres_exporter
ExecStart=/usr/local/bin/postgres_exporter
Restart=always

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now postgres_exporter
echo "PostgreSQL Exporter installed"


# Install MySQL and MySQL Exporter
echo "Installing MySQL Server..."
export DEBIAN_FRONTEND=noninteractive
debconf-set-selections <<< "mysql-server mysql-server/root_password password RootPassword123!"
debconf-set-selections <<< "mysql-server mysql-server/root_password_again password RootPassword123!"
apt install -y mysql-server
systemctl enable --now mysql

MYSQLD_PW="MysqlPassword123!"
mysql -u root -pRootPassword123! <<EOF
CREATE USER 'mysqld_exporter'@'localhost' IDENTIFIED BY '$MYSQLD_PW';
GRANT PROCESS, REPLICATION CLIENT, SELECT ON *.* TO 'mysqld_exporter'@'localhost';
FLUSH PRIVILEGES;
EOF

echo "Installing MySQL Exporter v$MYSQLD_EXPORTER_VERSION..."
useradd --no-create-home --shell /bin/false mysqld_exporter 2>/dev/null || true
wget -q https://github.com/prometheus/mysqld_exporter/releases/download/v${MYSQLD_EXPORTER_VERSION}/mysqld_exporter-${MYSQLD_EXPORTER_VERSION}.linux-amd64.tar.gz
tar xzf mysqld_exporter-${MYSQLD_EXPORTER_VERSION}.linux-amd64.tar.gz
cp mysqld_exporter-${MYSQLD_EXPORTER_VERSION}.linux-amd64/mysqld_exporter /usr/local/bin/

mkdir -p /etc/mysqld_exporter
cat <<EOF >/etc/mysqld_exporter/.my.cnf
[client]
user=mysqld_exporter
password=$MYSQLD_PW
EOF

cat <<EOF >/etc/systemd/system/mysqld_exporter.service
[Unit]
Description=MySQL Exporter (DB metrics)
After=network-online.target
Wants=network-online-target

[Service]
User=mysqld_exporter
ExecStart=/usr/local/bin/mysqld_exporter --config.my-cnf=/etc/mysqld_exporter/.my.cnf
Restart=always

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now mysqld_exporter
echo "MySQL Exporter installed"


# Install Prometheus
echo "Installing Prometheus v$PROM_VERSION..."
useradd --no-create-home --shell /bin/false prometheus 2>/dev/null || true
mkdir -p /etc/prometheus /var/lib/prometheus

wget -q https://github.com/prometheus/prometheus/releases/download/v${PROM_VERSION}/prometheus-${PROM_VERSION}.linux-amd64.tar.gz
tar xzf prometheus-${PROM_VERSION}.linux-amd64.tar.gz
cp prometheus-${PROM_VERSION}.linux-amd64/{prometheus,promtool} /usr/local/bin/
cp -r prometheus-${PROM_VERSION}.linux-amd64/{consoles,console_libraries} /etc/prometheus/

cat <<EOF >/etc/prometheus/prometheus.yml
global:
  scrape_interval: 15s

scrape_configs:
- job_name: 'prometheus'
  static_configs: [{ targets: ['localhost:9090'] }]
- job_name: 'node_exporter'
  static_configs: [{ targets: ['localhost:9100'] }]
- job_name: 'postgres_exporter'
  static_configs: [{ targets: ['localhost:9187'] }]
- job_name: 'mysqld_exporter'
  static_configs: [{ targets: ['localhost:9104'] }]
EOF

cat <<EOF >/etc/systemd/system/prometheus.service
[Unit]
Description=Prometheus Server (Scrapes metrics)
After=network-online.target
Wants=network-online.target

[Service]
User=prometheus
ExecStart=/usr/local/bin/prometheus --config.file=/etc/prometheus/prometheus.yml --storage.tsdb.path=/var/lib/prometheus

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now prometheus
echo "Prometheus installed"


# Install Grafana
echo "Installing Grafana v$GRAFANA_VERSION..."
mkdir -p /etc/apt/keyrings
wget -q -O - https://apt.grafana.com/gpg.key | gpg --dearmor | tee /etc/apt/keyrings/grafana.gpg >/dev/null
echo "deb [signed-by=/etc/apt/keyrings/grafana.gpg] https://apt.grafana.com stable main" \
  | tee /etc/apt/sources.list.d/grafana.list
apt update
apt install -y grafana=${GRAFANA_VERSION}*

systemctl enable --now grafana-server
echo "Grafana installed"

echo "Installation complete!"
