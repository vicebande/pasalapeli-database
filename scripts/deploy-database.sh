#!/bin/bash
set -euo pipefail

echo "=== Verificando MySQL en EC2-DATABASE ==="

if ! systemctl is-active --quiet mysql 2>/dev/null && ! service mysql status >/dev/null 2>&1; then
  echo "  MySQL no está corriendo, intentando iniciar..."
  sudo systemctl start mysql 2>/dev/null || sudo service mysql start 2>/dev/null || echo "  No se pudo iniciar MySQL via systemd/service"
fi

for i in $(seq 1 30); do
  if mysql -u root -p"${MYSQL_ROOT_PASSWORD_ENV}" -e "SELECT 1" >/dev/null 2>&1; then
    echo "  MySQL está disponible"
    break
  fi
  echo "  Esperando a MySQL... ($i/30)"
  sleep 2
done

mysql -u root -p"${MYSQL_ROOT_PASSWORD_ENV}" -e "CREATE DATABASE IF NOT EXISTS pasalapeli_db CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;" 2>&1 || true
mysql -u root -p"${MYSQL_ROOT_PASSWORD_ENV}" -e "SHOW TABLES FROM pasalapeli_db;" 2>&1 || true

echo "=== Verificación de EC2-DATABASE completada ==="
