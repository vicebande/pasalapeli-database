#!/bin/bash
set -euo pipefail

echo "=== Desplegando en EC2-APPS ==="

REPO_OWNER=${GITHUB_REPOSITORY_OWNER_ENV}
REF_NAME=${GITHUB_REF_NAME_ENV}
APP_DIR="/opt/pasalapeli"

sudo mkdir -p "$APP_DIR"
sudo chown "$(whoami)" "$APP_DIR"
cd "$APP_DIR"

# Clonar/actualizar todos los repositorios
for repo in pasalapeli-database pasalapeli-bff-service pasalapeli-movie-service pasalapeli-ticket-service pasalapeli-notification-service; do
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

# Escribir .env con valores del workflow
cat > .env << ENVEOF
MYSQL_ROOT_PASSWORD=${MYSQL_ROOT_PASSWORD_ENV}
MYSQL_DATABASE=pasalapeli_db
SPRING_DATASOURCE_USERNAME=${SPRING_DATASOURCE_USERNAME_ENV}
SPRING_DATASOURCE_PASSWORD=${SPRING_DATASOURCE_PASSWORD_ENV}
AZURE_AUTH_ENABLED=${AZURE_AUTH_ENABLED_ENV}
AZURE_CLIENT_ID=${AZURE_CLIENT_ID_ENV}
AZURE_TENANT_ID=${AZURE_TENANT_ID_ENV}
AZURE_APP_ID_URI=${AZURE_APP_ID_URI_ENV}
AZURE_AD_ISSUER_URI=${AZURE_AD_ISSUER_URI_ENV}
AZURE_AD_JWK_SET_URI=${AZURE_AD_JWK_SET_URI_ENV}
INTERNAL_API_TOKEN=${INTERNAL_API_TOKEN_ENV}
AWS_REGION=${AWS_REGION_ENV}
SNS_TOPIC_ARN=${SNS_TOPIC_ARN_ENV}
SQS_QUEUE_URL=${SQS_QUEUE_URL_ENV}
SQS_DLQ_URL=${SQS_DLQ_URL_ENV}
KINESIS_STREAM_VENTAS=${KINESIS_STREAM_VENTAS_ENV}
KINESIS_STREAM_SECURITY_LOGS=${KINESIS_STREAM_SECURITY_LOGS_ENV}
SPRING_DATASOURCE_URL=${SPRING_DATASOURCE_URL_ENV}
ENVEOF
chmod 600 .env

# Desplegar contenedores backend
docker compose -f docker-compose.appts.yml down --remove-orphans 2>/dev/null || true
docker compose -f docker-compose.appts.yml up -d --build

# Limpieza de recursos Docker obsoletos
docker container prune -f 2>/dev/null || true
docker image prune -f 2>/dev/null || true
docker builder prune -f 2>/dev/null || true

# Verificación de salud
echo "==> Verificando salud de contenedores en EC2-APPS"
sleep 60
docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"

for svc in pasalapeli-mysql pasalapeli-bff-service pasalapeli-movie-service pasalapeli-ticket-service pasalapeli-notification-service; do
  status=$(docker inspect --format='{{.State.Health.Status}}' "$svc" 2>/dev/null || echo "no-healthcheck")
  echo "  $svc: $status"
  if [ "$status" != "healthy" ] && [ "$status" != "no-healthcheck" ]; then
    echo "  ERROR: $svc no está healthy"
    docker logs --tail 20 "$svc" 2>&1 || true
    exit 1
  fi
done

# Comprobar endpoints críticos
echo "==> Probando endpoints en EC2-APPS"
code=$(curl -s -o /dev/null -w '%{http_code}' --connect-timeout 10 --max-time 15 http://127.0.0.1:8080/api/cartelera?todas=true)
echo "  /api/cartelera: $code (esperado 200)"
if [ "$code" != "200" ]; then
  echo "  ERROR: /api/cartelera retornó $code"
  exit 1
fi

echo "=== Despliegue en EC2-APPS completado ==="
