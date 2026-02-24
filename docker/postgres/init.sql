-- PostgreSQL init: create the exporter user with the required role.
-- The password is injected via the POSTGRES_EXPORTER_PASSWORD env variable
-- which is read by the entrypoint script (see docker-compose.yml command override).
-- This script runs as the superuser (POSTGRES_USER) on first container start.

DO
$$
BEGIN
  IF NOT EXISTS (
    SELECT FROM pg_catalog.pg_roles WHERE rolname = 'postgres_exporter'
  ) THEN
    CREATE USER postgres_exporter WITH PASSWORD 'ExporterPgPass123!';
  END IF;
END
$$;

GRANT pg_monitor TO postgres_exporter;

