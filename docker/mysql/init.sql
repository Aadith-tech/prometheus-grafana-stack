-- MySQL init: create the exporter user with minimum required privileges.
-- Runs on first container start as root.

CREATE USER IF NOT EXISTS 'mysqld_exporter'@'%' IDENTIFIED BY 'MysqlPassword123!';
GRANT PROCESS, REPLICATION CLIENT, SELECT ON *.* TO 'mysqld_exporter'@'%';
FLUSH PRIVILEGES;

