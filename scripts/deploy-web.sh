#!/bin/bash
set -euo pipefail

echo "=== Desplegando en EC2-WEB ==="

REPO_OWNER=${GITHUB_REPOSITORY_OWNER_ENV}
REF_NAME=${GITHUB_REF_NAME_ENV}
APP_DIR="/opt/pasalapeli"

sudo mkdir -p "$APP_DIR"
sudo chown "$(whoami)" "$APP_DIR"
cd "$APP_DIR"

# Clonar/actualizar repositorios necesarios
for repo in pasalapeli-database pasalapeli-frontend; do
  if [ -d "$repo/.git" ]; then
    echo "Actualizando $repo..."
    cd "$repo"
    git fetch --prune origin
    git reset --hard origin/${REF_NAME}
    cd ..
  else
    echo "Clonando $repo..."
    git clone "https://github.com/${REPO_OWNER}/${repo}.git"
  fi
done

cd "$APP_DIR/pasalapeli-database"

# Desplegar frontend
docker compose -f docker-compose.web.yml down --remove-orphans 2>/dev/null || true
docker compose -f docker-compose.web.yml up -d --build frontend

# Limpieza de recursos Docker obsoletos
docker container prune -f 2>/dev/null || true
docker image prune -f 2>/dev/null || true
docker builder prune -f 2>/dev/null || true

# Verificación de salud
echo "==> Verificando salud del frontend en EC2-WEB"
sleep 45
docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"

status=$(docker inspect --format='{{.State.Health.Status}}' pasalapeli-frontend 2>/dev/null || echo "no-healthcheck")
echo "  pasalapeli-frontend: $status"
if [ "$status" != "healthy" ] && [ "$status" != "no-healthcheck" ]; then
  echo "  ERROR: pasalapeli-frontend no está healthy"
  docker logs --tail 20 pasalapeli-frontend 2>&1 || true
  exit 1
fi

# Comprobar endpoint WebSocket
echo "==> Probando WebSocket en EC2-WEB"
code=$(curl -s -o /dev/null -w '%{http_code}' --connect-timeout 10 --max-time 15 -k https://localhost/ws)
echo "  /ws: $code (esperado 200)"
if [ "$code" != "200" ]; then
  echo "  ERROR: /ws retornó $code"
  exit 1
fi

echo "=== Despliegue en EC2-WEB completado ==="
