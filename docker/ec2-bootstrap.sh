#!/bin/bash
# =============================================================================
# EC2 Bootstrap – Monitoring Stack (Docker)
# Tested on: Amazon Linux 2023 / Ubuntu 22.04 / Ubuntu 24.04
#
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/<YOU>/monitoring-stack/main/docker/ec2-bootstrap.sh | bash
#   -- OR --
#   chmod +x ec2-bootstrap.sh && sudo bash ec2-bootstrap.sh
# =============================================================================

set -euo pipefail

# ── Colours ───────────────────────────────────────────────────────────────────
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'
info()  { echo -e "${GREEN}[INFO]${NC}  $*"; }
warn()  { echo -e "${YELLOW}[WARN]${NC}  $*"; }
error() { echo -e "${RED}[ERROR]${NC} $*"; exit 1; }

# ── Detect OS ─────────────────────────────────────────────────────────────────
if [ -f /etc/os-release ]; then
  . /etc/os-release
  OS_ID="${ID}"
else
  error "Cannot detect OS."
fi

info "Detected OS: ${PRETTY_NAME:-$OS_ID}"

# ── Install Docker ────────────────────────────────────────────────────────────
install_docker() {
  if command -v docker &>/dev/null; then
    info "Docker already installed: $(docker --version)"
    return
  fi

  info "Installing Docker..."
  case "$OS_ID" in
    amzn)
      # Amazon Linux 2023
      dnf update -y
      dnf install -y docker
      systemctl enable --now docker
      ;;
    ubuntu|debian)
      apt-get update -y
      apt-get install -y ca-certificates curl gnupg lsb-release
      install -m 0755 -d /etc/apt/keyrings
      curl -fsSL https://download.docker.com/linux/ubuntu/gpg \
        | gpg --dearmor -o /etc/apt/keyrings/docker.gpg
      chmod a+r /etc/apt/keyrings/docker.gpg
      echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] \
        https://download.docker.com/linux/ubuntu $(lsb_release -cs) stable" \
        | tee /etc/apt/sources.list.d/docker.list > /dev/null
      apt-get update -y
      apt-get install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin
      systemctl enable --now docker
      ;;
    *)
      error "Unsupported OS: $OS_ID. Install Docker manually then re-run."
      ;;
  esac

  # Allow ec2-user / ubuntu to run docker without sudo
  CURRENT_USER="${SUDO_USER:-$(whoami)}"
  usermod -aG docker "$CURRENT_USER" 2>/dev/null || true
  info "Docker installed: $(docker --version)"
}

install_docker

# Verify docker compose plugin
if ! docker compose version &>/dev/null; then
  error "docker compose plugin not found. Install Docker >= 24.x"
fi
info "Docker Compose: $(docker compose version)"

# ── Create project directory ──────────────────────────────────────────────────
DEPLOY_DIR="/opt/monitoring-stack"
info "Setting up project at $DEPLOY_DIR ..."
mkdir -p "$DEPLOY_DIR"/{prometheus,postgres,mysql,grafana/provisioning/datasources}

# ── Write all config files inline ─────────────────────────────────────────────

# .env  (⚠ change passwords before running in production)
cat > "$DEPLOY_DIR/.env" <<'ENVEOF'
POSTGRES_USER=postgres
POSTGRES_PASSWORD=StrongPassword123!
POSTGRES_DB=postgres

POSTGRES_EXPORTER_USER=postgres_exporter
POSTGRES_EXPORTER_PASSWORD=ExporterPgPass123!

MYSQL_ROOT_PASSWORD=RootPassword123!
MYSQL_DATABASE=appdb
MYSQL_EXPORTER_USER=mysqld_exporter
MYSQL_EXPORTER_PASSWORD=MysqlPassword123!

GF_SECURITY_ADMIN_USER=admin
GF_SECURITY_ADMIN_PASSWORD=admin123!
GF_USERS_ALLOW_SIGN_UP=false
ENVEOF

# prometheus/prometheus.yml
cat > "$DEPLOY_DIR/prometheus/prometheus.yml" <<'PROMEOF'
global:
  scrape_interval: 15s
  evaluation_interval: 15s

scrape_configs:
  - job_name: 'prometheus'
    static_configs:
      - targets: ['prometheus:9090']

  - job_name: 'node_exporter'
    static_configs:
      - targets: ['node-exporter:9100']

  - job_name: 'postgresql'
    static_configs:
      - targets: ['postgres-exporter:9187']

  - job_name: 'mysql'
    static_configs:
      - targets: ['mysqld-exporter:9104']
PROMEOF

# postgres/init.sql
cat > "$DEPLOY_DIR/postgres/init.sql" <<'PGEOF'
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT FROM pg_catalog.pg_roles WHERE rolname = 'postgres_exporter'
  ) THEN
    CREATE USER postgres_exporter WITH PASSWORD 'ExporterPgPass123!';
  END IF;
END
$$;
GRANT pg_monitor TO postgres_exporter;
PGEOF

# mysql/init.sql
cat > "$DEPLOY_DIR/mysql/init.sql" <<'MYEOF'
CREATE USER IF NOT EXISTS 'mysqld_exporter'@'%' IDENTIFIED BY 'MysqlPassword123!';
GRANT PROCESS, REPLICATION CLIENT, SELECT ON *.* TO 'mysqld_exporter'@'%';
FLUSH PRIVILEGES;
MYEOF

# mysql/.my.cnf
cat > "$DEPLOY_DIR/mysql/.my.cnf" <<'MYCNFEOF'
[client]
user=mysqld_exporter
password=MysqlPassword123!
MYCNFEOF

# grafana datasource provisioning
cat > "$DEPLOY_DIR/grafana/provisioning/datasources/prometheus.yml" <<'GRAFEOF'
apiVersion: 1
datasources:
  - name: Prometheus
    type: prometheus
    access: proxy
    url: http://prometheus:9090
    isDefault: true
    editable: true
GRAFEOF

# docker-compose.yml
cat > "$DEPLOY_DIR/docker-compose.yml" <<'COMPOSEEOF'
version: "3.9"

networks:
  monitoring:
    driver: bridge

volumes:
  prometheus-data:
  grafana-data:
  postgres-data:
  mysql-data:

services:

  prometheus:
    image: prom/prometheus:v3.1.0
    container_name: prometheus
    restart: unless-stopped
    command:
      - "--config.file=/etc/prometheus/prometheus.yml"
      - "--storage.tsdb.path=/prometheus"
      - "--web.console.libraries=/usr/share/prometheus/console_libraries"
      - "--web.console.templates=/usr/share/prometheus/consoles"
      - "--web.enable-lifecycle"
    volumes:
      - ./prometheus/prometheus.yml:/etc/prometheus/prometheus.yml:ro
      - prometheus-data:/prometheus
    ports:
      - "9090:9090"
    networks:
      - monitoring
    healthcheck:
      test: ["CMD", "wget", "--no-verbose", "--tries=1", "--spider", "http://localhost:9090/-/healthy"]
      interval: 15s
      timeout: 5s
      retries: 3
      start_period: 10s

  node-exporter:
    image: prom/node-exporter:v1.8.2
    container_name: node-exporter
    restart: unless-stopped
    pid: host
    command:
      - "--path.rootfs=/host"
      - "--collector.filesystem.mount-points-exclude=^/(sys|proc|dev|host|etc)($$|/)"
    volumes:
      - /proc:/host/proc:ro
      - /sys:/host/sys:ro
      - /:/host:ro,rslave
    ports:
      - "9100:9100"
    networks:
      - monitoring

  postgres:
    image: postgres:16
    container_name: postgres
    restart: unless-stopped
    env_file: .env
    environment:
      POSTGRES_USER: ${POSTGRES_USER}
      POSTGRES_PASSWORD: ${POSTGRES_PASSWORD}
      POSTGRES_DB: ${POSTGRES_DB}
    volumes:
      - postgres-data:/var/lib/postgresql/data
      - ./postgres/init.sql:/docker-entrypoint-initdb.d/init.sql:ro
    ports:
      - "5432:5432"
    networks:
      - monitoring
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U ${POSTGRES_USER:-postgres} -d ${POSTGRES_DB:-postgres}"]
      interval: 10s
      timeout: 5s
      retries: 5
      start_period: 20s

  postgres-exporter:
    image: quay.io/prometheuscommunity/postgres-exporter:v0.15.0
    container_name: postgres-exporter
    restart: unless-stopped
    env_file: .env
    environment:
      DATA_SOURCE_NAME: "postgresql://${POSTGRES_EXPORTER_USER:-postgres_exporter}:${POSTGRES_EXPORTER_PASSWORD}@postgres:5432/${POSTGRES_DB:-postgres}?sslmode=disable"
    ports:
      - "9187:9187"
    networks:
      - monitoring
    depends_on:
      postgres:
        condition: service_healthy

  mysql:
    image: mysql:8.4
    container_name: mysql
    restart: unless-stopped
    env_file: .env
    environment:
      MYSQL_ROOT_PASSWORD: ${MYSQL_ROOT_PASSWORD}
      MYSQL_DATABASE: ${MYSQL_DATABASE}
    volumes:
      - mysql-data:/var/lib/mysql
      - ./mysql/init.sql:/docker-entrypoint-initdb.d/init.sql:ro
    ports:
      - "3306:3306"
    networks:
      - monitoring
    healthcheck:
      test: ["CMD", "mysqladmin", "ping", "-h", "localhost", "-uroot", "-p${MYSQL_ROOT_PASSWORD}"]
      interval: 10s
      timeout: 5s
      retries: 5
      start_period: 30s

  mysqld-exporter:
    image: prom/mysqld-exporter:v0.15.1
    container_name: mysqld-exporter
    restart: unless-stopped
    command:
      - "--config.my-cnf=/etc/.my.cnf"
      - "--collect.info_schema.processlist"
      - "--collect.info_schema.tables"
      - "--collect.global_status"
      - "--mysqld.address=mysql:3306"
    volumes:
      - ./mysql/.my.cnf:/etc/.my.cnf:ro
    ports:
      - "9104:9104"
    networks:
      - monitoring
    depends_on:
      mysql:
        condition: service_healthy

  grafana:
    image: grafana/grafana:11.4.0
    container_name: grafana
    restart: unless-stopped
    env_file: .env
    environment:
      GF_SECURITY_ADMIN_USER: ${GF_SECURITY_ADMIN_USER:-admin}
      GF_SECURITY_ADMIN_PASSWORD: ${GF_SECURITY_ADMIN_PASSWORD}
      GF_USERS_ALLOW_SIGN_UP: ${GF_USERS_ALLOW_SIGN_UP:-false}
    volumes:
      - grafana-data:/var/lib/grafana
      - ./grafana/provisioning:/etc/grafana/provisioning:ro
    ports:
      - "3000:3000"
    networks:
      - monitoring
    depends_on:
      prometheus:
        condition: service_healthy
    healthcheck:
      test: ["CMD", "wget", "--no-verbose", "--tries=1", "--spider", "http://localhost:3000/api/health"]
      interval: 15s
      timeout: 5s
      retries: 3
      start_period: 20s
COMPOSEEOF

# ── Launch the stack ──────────────────────────────────────────────────────────
info "Starting monitoring stack..."
cd "$DEPLOY_DIR"
docker compose pull
docker compose up -d

info "Waiting for services to become healthy (up to 60s)..."
sleep 60
docker compose ps

# ── Print summary ─────────────────────────────────────────────────────────────
PUBLIC_IP=$(curl -sf http://169.254.169.254/latest/meta-data/public-ipv4 2>/dev/null || curl -sf https://api.ipify.org || echo "<EC2-PUBLIC-IP>")

echo ""
echo -e "${GREEN}=============================================${NC}"
echo -e "${GREEN}  Monitoring Stack is UP!${NC}"
echo -e "${GREEN}=============================================${NC}"
echo ""
echo -e "  Grafana     →  http://${PUBLIC_IP}:3000   (admin / admin123!)"
echo -e "  Prometheus  →  http://${PUBLIC_IP}:9090"
echo -e "  Node Exp.   →  http://${PUBLIC_IP}:9100/metrics"
echo ""
echo -e "${YELLOW}⚠  Open these ports in your EC2 Security Group:${NC}"
echo -e "   TCP 3000 (Grafana), 9090 (Prometheus), 9100 (Node Exporter)"
echo -e "   TCP 9187 (postgres_exporter), 9104 (mysqld_exporter)"
echo ""
echo -e "${YELLOW}⚠  Change passwords in ${DEPLOY_DIR}/.env for production!${NC}"
echo ""
echo "Project files: $DEPLOY_DIR"
echo "Logs:          docker compose -f $DEPLOY_DIR/docker-compose.yml logs -f"

