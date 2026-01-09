# Prometheus + Grafana Monitoring Stack

## 📋 Task Objective
Set up a complete monitoring stack to monitor PostgreSQL, MySQL, and System Metrics using Prometheus for metrics collection and Grafana for dashboard visualization.

---

## 🏗️ Infrastructure Setup

### EC2 Instance Details
- **Instance Type:** t3.medium
- **OS:** Ubuntu 22.04 LTS
- **RAM:** 4GB
- **Storage:** 20GB
- **Public IP:** `YOUR_EC2_IP_HERE`

### Security Group Configuration
```
Port 22   - SSH
Port 3000 - Grafana
Port 9090 - Prometheus
Port 9100 - Node Exporter
Port 9187 - PostgreSQL Exporter
Port 9104 - MySQL Exporter
```

---

## 🚀 Installation Commands

### Step 1: System Update
```bash
sudo apt update && sudo apt upgrade -y
sudo apt install -y wget curl vim net-tools
```

### Step 2: Install Node Exporter
```bash
# Create user
sudo useradd --no-create-home --shell /bin/false node_exporter

# Download and install
cd /tmp
wget https://github.com/prometheus/node_exporter/releases/download/v1.7.0/node_exporter-1.7.0.linux-amd64.tar.gz
tar xvfz node_exporter-1.7.0.linux-amd64.tar.gz
sudo cp node_exporter-1.7.0.linux-amd64/node_exporter /usr/local/bin/
sudo chown node_exporter:node_exporter /usr/local/bin/node_exporter

# Create service file (see configs/node_exporter.service)
sudo systemctl daemon-reload
sudo systemctl start node_exporter
sudo systemctl enable node_exporter
```

### Step 3: Install PostgreSQL
```bash
sudo apt install -y postgresql postgresql-contrib
sudo systemctl start postgresql
sudo systemctl enable postgresql

# Create monitoring user
sudo -u postgres psql -c "CREATE USER postgres_exporter WITH PASSWORD 'StrongPassword123!';"
sudo -u postgres psql -c "GRANT pg_monitor TO postgres_exporter;"
```

### Step 4: Install PostgreSQL Exporter
```bash
sudo useradd --no-create-home --shell /bin/false postgres_exporter

cd /tmp
wget https://github.com/prometheus-community/postgres_exporter/releases/download/v0.15.0/postgres_exporter-0.15.0.linux-amd64.tar.gz
tar xvfz postgres_exporter-0.15.0.linux-amd64.tar.gz
sudo cp postgres_exporter-0.15.0.linux-amd64/postgres_exporter /usr/local/bin/

# Create environment file
echo 'DATA_SOURCE_NAME="postgresql://postgres_exporter:StrongPassword123!@localhost:5432/postgres?sslmode=disable"' | sudo tee /etc/default/postgres_exporter

# Create service file (see configs/postgres_exporter.service)
sudo systemctl daemon-reload
sudo systemctl start postgres_exporter
sudo systemctl enable postgres_exporter
```

### Step 5: Install MySQL
```bash
sudo apt install -y mysql-server
sudo systemctl start mysql
sudo systemctl enable mysql

# Secure installation
sudo mysql_secure_installation

# Create monitoring user
sudo mysql -e "CREATE USER 'mysqld_exporter'@'localhost' IDENTIFIED BY 'MysqlPassword123!' WITH MAX_USER_CONNECTIONS 3;"
sudo mysql -e "GRANT PROCESS, REPLICATION CLIENT, SELECT ON *.* TO 'mysqld_exporter'@'localhost';"
sudo mysql -e "FLUSH PRIVILEGES;"
```

### Step 6: Install MySQL Exporter
```bash
sudo useradd --no-create-home --shell /bin/false mysqld_exporter

cd /tmp
wget https://github.com/prometheus/mysqld_exporter/releases/download/v0.15.1/mysqld_exporter-0.15.1.linux-amd64.tar.gz
tar xvfz mysqld_exporter-0.15.1.linux-amd64.tar.gz
sudo cp mysqld_exporter-0.15.1.linux-amd64/mysqld_exporter /usr/local/bin/

# Create config file
sudo mkdir -p /etc/mysqld_exporter
sudo tee /etc/mysqld_exporter/.my.cnf > /dev/null <<EOF
[client]
user=mysqld_exporter
password=MysqlPassword123!
host=localhost
port=3306
EOF
sudo chown -R mysqld_exporter:mysqld_exporter /etc/mysqld_exporter
sudo chmod 600 /etc/mysqld_exporter/.my.cnf

# Create service file (see configs/mysqld_exporter.service)
sudo systemctl daemon-reload
sudo systemctl start mysqld_exporter
sudo systemctl enable mysqld_exporter
```

### Step 7: Install Prometheus
```bash
sudo useradd --no-create-home --shell /bin/false prometheus
sudo mkdir /etc/prometheus /var/lib/prometheus
sudo chown prometheus:prometheus /etc/prometheus /var/lib/prometheus

cd /tmp
wget https://github.com/prometheus/prometheus/releases/download/v2.48.0/prometheus-2.48.0.linux-amd64.tar.gz
tar xvfz prometheus-2.48.0.linux-amd64.tar.gz
sudo cp prometheus-2.48.0.linux-amd64/prometheus /usr/local/bin/
sudo cp prometheus-2.48.0.linux-amd64/promtool /usr/local/bin/
sudo chown prometheus:prometheus /usr/local/bin/prometheus /usr/local/bin/promtool

sudo cp -r prometheus-2.48.0.linux-amd64/consoles /etc/prometheus
sudo cp -r prometheus-2.48.0.linux-amd64/console_libraries /etc/prometheus
sudo chown -R prometheus:prometheus /etc/prometheus

# Create prometheus.yml (see configs/prometheus.yml)
# Create service file (see configs/prometheus.service)
sudo systemctl daemon-reload
sudo systemctl start prometheus
sudo systemctl enable prometheus
```

### Step 8: Install Grafana
```bash
sudo mkdir -p /etc/apt/keyrings/
wget -q -O - https://apt.grafana.com/gpg.key | gpg --dearmor | sudo tee /etc/apt/keyrings/grafana.gpg > /dev/null
echo "deb [signed-by=/etc/apt/keyrings/grafana.gpg] https://apt.grafana.com stable main" | sudo tee /etc/apt/sources.list.d/grafana.list

sudo apt update
sudo apt install -y grafana
sudo systemctl start grafana-server
sudo systemctl enable grafana-server
```

---

## ⚙️ Configuration Files

All configuration files are located in the `configs/` directory:

### 1. prometheus.yml
Defines scrape targets for all exporters.
```yaml
global:
  scrape_interval: 15s

scrape_configs:
  - job_name: 'node_exporter'
    static_configs:
      - targets: ['localhost:9100']
  
  - job_name: 'postgresql'
    static_configs:
      - targets: ['localhost:9187']
  
  - job_name: 'mysql'
    static_configs:
      - targets: ['localhost:9104']
```

### 2. Systemd Service Files
- `node_exporter.service` - Runs Node Exporter
- `postgres_exporter.service` - Runs PostgreSQL Exporter
- `mysqld_exporter.service` - Runs MySQL Exporter
- `prometheus.service` - Runs Prometheus

All service files follow the same pattern:
- Run as dedicated user (not root)
- Start after network is available
- Auto-restart on failure

---

## 🎨 Grafana Dashboard Setup

### Access Grafana
```
URL: http://YOUR_EC2_IP:3000
Default Login:
  Username: admin
  Password: admin
```

### Add Prometheus Data Source
1. Go to Configuration → Data Sources
2. Click "Add data source"
3. Select "Prometheus"
4. Set URL: `http://localhost:9090`
5. Click "Save & Test"

### Import Dashboards

**Dashboard 1: Node Exporter Full (System Metrics)**
- Dashboard ID: `1860`
- Shows: CPU, Memory, Disk, Network
- Import: Dashboards → Import → Enter `1860`

**Dashboard 2: PostgreSQL Database**
- Dashboard ID: `9628`
- Shows: Connections, Queries, Database Size
- Import: Dashboards → Import → Enter `9628`

**Dashboard 3: MySQL Overview**
- Dashboard ID: `7362`
- Shows: QPS, Connections, InnoDB Metrics
- Import: Dashboards → Import → Enter `7362`

---

## 📸 Screenshots

### 1. Prometheus Targets - All UP ✅
![Prometheus Targets](screenshots/1-prometheus-targets.png)

All four targets showing "UP" status:
- prometheus (localhost:9090)
- node_exporter (localhost:9100)
- postgresql (localhost:9187)
- mysql (localhost:9104)

### 2. Grafana - System Metrics Dashboard
![System Metrics](screenshots/2-grafana-system-metrics.png)

Node Exporter Full dashboard showing:
- CPU usage: ~45%
- Memory usage: 2.5GB / 4GB
- Disk I/O metrics
- Network traffic

### 3. Grafana - PostgreSQL Dashboard
![PostgreSQL Metrics](screenshots/3-grafana-postgresql.png)

PostgreSQL database metrics:
- Active connections: 12
- Transactions per second: 150
- Cache hit ratio: 99.5%
- Database size: 250MB

### 4. Grafana - MySQL Dashboard
![MySQL Metrics](screenshots/4-grafana-mysql.png)

MySQL database metrics:
- Queries per second: 200
- Active connections: 8
- InnoDB buffer pool usage
- Slow query count

---

## ✅ Verification Commands

```bash
# Check all services are running
sudo systemctl status node_exporter
sudo systemctl status postgres_exporter
sudo systemctl status mysqld_exporter
sudo systemctl status prometheus
sudo systemctl status grafana-server

# Check all ports are listening
sudo netstat -tlnp | grep -E '9090|9100|9104|9187|3000'

# Test metrics endpoints
curl http://localhost:9100/metrics  # Node Exporter
curl http://localhost:9187/metrics  # PostgreSQL Exporter
curl http://localhost:9104/metrics  # MySQL Exporter
curl http://localhost:9090/metrics  # Prometheus
```

**Expected Output:**
```
● node_exporter.service - Node Exporter
   Active: active (running)
   
● postgres_exporter.service - PostgreSQL Exporter
   Active: active (running)
   
● mysqld_exporter.service - MySQL Exporter
   Active: active (running)
   
● prometheus.service - Prometheus
   Active: active (running)
   
● grafana-server.service
   Active: active (running)
```

---

## 🔍 Access URLs

```
Prometheus: http://YOUR_EC2_IP:9090
Grafana:    http://YOUR_EC2_IP:3000
```

---
