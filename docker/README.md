# Monitoring Stack – Docker Edition

> Docker Compose–based setup for **Prometheus**, **Node Exporter**, **PostgreSQL**, **postgres_exporter**, **MySQL**, **mysqld_exporter**, and **Grafana**.
> For the host-level (bare-metal / systemd) setup see [`../setup-scripts/install-all.sh`](../setup-scripts/install-all.sh).

---

## Architecture

```
                  ┌─────────────────────────────────────┐
                  │          monitoring  network          │
                  │                                       │
  ┌─────────┐     │  ┌────────────┐   ┌───────────────┐  │
  │  Host   │─────┼─▶│ Prometheus │◀──│ node-exporter │  │
  │ Browser │     │  │  :9090     │   │    :9100      │  │
  └─────────┘     │  └─────┬──────┘   └───────────────┘  │
                  │        │                               │
                  │  ┌─────▼──────────────────────┐       │
                  │  │  Grafana  :3000             │       │
                  │  └─────────────────────────────┘       │
                  │                                       │
                  │  ┌──────────┐  ┌──────────────────┐  │
                  │  │PostgreSQL│◀─│ postgres-exporter │  │
                  │  │  :5432   │  │     :9187         │  │
                  │  └──────────┘  └──────────────────┘  │
                  │                                       │
                  │  ┌──────────┐  ┌──────────────────┐  │
                  │  │  MySQL   │◀─│  mysqld-exporter  │  │
                  │  │  :3306   │  │     :9104         │  │
                  │  └──────────┘  └──────────────────┘  │
                  └─────────────────────────────────────┘
```

---

## Prerequisites

| Tool | Min version |
|------|-------------|
| Docker | 24.x |
| Docker Compose (plugin) | v2.x |

---

## 🚀 Run on AWS EC2 (Simplest Way)

### Step 1 — Launch an EC2 instance

| Setting | Recommended value |
|---------|-------------------|
| AMI | **Amazon Linux 2023** or **Ubuntu 24.04 LTS** |
| Instance type | `t3.medium` (2 vCPU / 4 GB RAM) or larger |
| Storage | 20 GB gp3 |
| Key pair | your existing key pair |

### Step 2 — Open Security Group inbound ports

| Port | Purpose |
|------|---------|
| 22 | SSH |
| 3000 | Grafana |
| 9090 | Prometheus |
| 9100 | Node Exporter |
| 9187 | postgres_exporter |
| 9104 | mysqld_exporter |

### Step 3 — SSH in and run ONE command

```bash
ssh -i your-key.pem ec2-user@<EC2-PUBLIC-IP>   # Amazon Linux
# or
ssh -i your-key.pem ubuntu@<EC2-PUBLIC-IP>      # Ubuntu

# Then run the bootstrap script:
sudo bash ec2-bootstrap.sh
```

**Or copy + run in one shot:**

```bash
scp -i your-key.pem docker/ec2-bootstrap.sh ec2-user@<EC2-PUBLIC-IP>:~
ssh -i your-key.pem ec2-user@<EC2-PUBLIC-IP> "sudo bash ec2-bootstrap.sh"
```

The script will:
1. Detect the OS (Amazon Linux 2023 or Ubuntu) and install Docker automatically
2. Write all config files to `/opt/monitoring-stack/`
3. Pull all images and start the stack with `docker compose up -d`
4. Print all URLs when done

### Step 4 — Open Grafana

```
http://<EC2-PUBLIC-IP>:3000
Login: admin / admin123!
```

Prometheus is **auto-provisioned** as a datasource. Import dashboards:
- **1860** – Node Exporter Full
- **9628** – PostgreSQL
- **7362** – MySQL

---

## Local Quick Start

```bash
# 1. Navigate into the docker folder
cd monitoring-stack/docker

# 2. (Optional) Edit credentials in .env before first run
nano .env

# 3. Start the full stack
docker compose up -d

# 4. Check all services are healthy
docker compose ps

# 5. Open Grafana
open http://localhost:3000
```

Default Grafana login: **admin / admin123!** (change in `.env`)

---

## Services & Ports

| Service | Image | Host Port | Purpose |
|---------|-------|-----------|---------|
| `prometheus` | `prom/prometheus:v3.1.0` | 9090 | Metrics collection & storage |
| `node-exporter` | `prom/node-exporter:v1.8.2` | 9100 | Host OS metrics |
| `postgres` | `postgres:16` | 5432 | PostgreSQL database |
| `postgres-exporter` | `quay.io/prometheuscommunity/postgres-exporter:v0.15.0` | 9187 | PostgreSQL metrics |
| `mysql` | `mysql:8.4` | 3306 | MySQL database |
| `mysqld-exporter` | `prom/mysqld-exporter:v0.15.1` | 9104 | MySQL metrics |
| `grafana` | `grafana/grafana:11.4.0` | 3000 | Dashboards & visualisation |

---

## Configuration Files

```
docker/
├── .env                                      # Secrets & image versions
├── docker-compose.yml                        # All service definitions
├── prometheus/
│   └── prometheus.yml                        # Scrape configs (uses container names)
├── postgres/
│   └── init.sql                              # Creates postgres_exporter user
├── mysql/
│   ├── init.sql                              # Creates mysqld_exporter user
│   └── .my.cnf                              # mysqld_exporter credentials file
└── grafana/
    └── provisioning/
        └── datasources/
            └── prometheus.yml                # Auto-wires Prometheus datasource
```

---

## Environment Variables (`.env`)

| Variable | Default | Description |
|----------|---------|-------------|
| `POSTGRES_USER` | `postgres` | PostgreSQL superuser |
| `POSTGRES_PASSWORD` | — | PostgreSQL superuser password |
| `POSTGRES_DB` | `postgres` | Default database |
| `POSTGRES_EXPORTER_USER` | `postgres_exporter` | Exporter DB user |
| `POSTGRES_EXPORTER_PASSWORD` | — | Exporter DB password |
| `MYSQL_ROOT_PASSWORD` | — | MySQL root password |
| `MYSQL_DATABASE` | `appdb` | Default MySQL database |
| `MYSQL_EXPORTER_USER` | `mysqld_exporter` | Exporter DB user |
| `MYSQL_EXPORTER_PASSWORD` | — | Exporter DB password |
| `GF_SECURITY_ADMIN_USER` | `admin` | Grafana admin username |
| `GF_SECURITY_ADMIN_PASSWORD` | — | Grafana admin password |

> ⚠️ **Never commit `.env` with real passwords to version control.** Add `.env` to `.gitignore`.

---

## Useful Commands

```bash
# Tail logs for a specific service
docker compose logs -f prometheus

# Reload Prometheus config without restart
curl -X POST http://localhost:9090/-/reload

# Stop the stack (keep volumes)
docker compose down

# Stop and remove all volumes (full reset)
docker compose down -v

# Rebuild images (not needed for official images)
docker compose pull && docker compose up -d
```

---

## Difference vs Host-Level Setup

| Aspect | Host setup (`setup-scripts/`) | Docker setup (`docker/`) |
|--------|-------------------------------|--------------------------|
| Runtime | systemd services | Docker Compose |
| Networking | `localhost` | Container DNS names |
| Secrets | `/etc/default/*` files | `.env` file |
| Persistence | Host filesystem | Named Docker volumes |
| Portability | Ubuntu/Debian only | Any Docker host |
| Isolation | Shared OS | Each service in own container |

---

## Recommended Grafana Dashboards

Import these from [grafana.com/grafana/dashboards](https://grafana.com/grafana/dashboards):

| Dashboard | ID |
|-----------|----|
| Node Exporter Full | `1860` |
| PostgreSQL Database | `9628` |
| MySQL Overview | `7362` |
| Prometheus Stats | `3662` |

