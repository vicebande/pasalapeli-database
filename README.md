# pasalapeli-database (Orquestador CI/CD - Topología 3 EC2)

Repositorio propietario de la **infraestructura compartida** y **orquestador del despliegue** de Pasa La Peli en AWS Academy (topología de 3 instancias EC2). Despliega, vía **GitHub Actions + SSH** (sin Terraform, sin EKS):

- **EC2-APPS** (`pasalapeli-apps`): BFF (8080), movie-service (8082), ticket-service (8083), notification-service (8084) + mensajería AWS SNS/SQS/Kinesis vía **LabRole + IMDSv2** (rol de instancia, rotación automática).
- **EC2-WEB** (`pasalapeli-web`): Frontend Angular + Nginx (puerto 80/443, HTTPS con Let's Encrypt, proxy `/api` → EC2-APPS:8080, WebSocket `/ws` para métricas tiempo real).
- **EC2-DATABASE** (`pasalapeli-bdd`): MySQL 8 nativo (no Docker) con `pasalapeli_db` y script `init.sql` (9 tablas).

## Arquitectura actual (3 EC2)

```
Usuario/Navegador ── HTTPS ──> EC2-WEB (Nginx + Angular)
                              │ proxy /api y /ws
                              ▼
                          EC2-APPS (BFF:8080, movie:8082, ticket:8083, notification:8084)
                              │ JDBC
                              ▼
                          EC2-DATABASE (MySQL 8 nativo, pasalapeli_db)

Credenciales AWS: LabRole vía IMDSv2 en EC2-APPS (cadena por defecto del SDK, rotación automática).
Sin credenciales estáticas, sin AWS_ACCESS_KEY_ID/SECRET/SESSION_TOKEN hardcodeados.
```

## Despliegue CI/CD (GitHub Actions → 3 EC2)

Este repo es el **orquestador**. El workflow `.github/workflows/bootstrap.yml` se ejecuta en cada `push` a `main` o `fix/reconciliar-prod-cicd`:

1. **Quality Gate**: SonarCloud (bloquea si falla).
2. **Deploy EC2-APPS**: SSH → clona repos → escribe `.env` → `docker compose -f docker-compose.appts.yml up -d` → limpieza Docker (contenedores/imágenes huérfanas, sin tocar volúmenes) → verificación de salud (`docker ps`, endpoints críticos).
3. **Deploy EC2-WEB**: SSH → clona repos → `docker compose -f docker-compose.web.yml up -d --build frontend` → limpieza Docker → verificación de salud (contenedor + endpoint `/ws`).
4. **Verify EC2-DATABASE**: SSH → verifica MySQL disponible, base de datos `pasalapeli_db` y tablas creadas.

### GitHub Secrets requeridos (configurar en Settings → Secrets and variables → Actions)

| Secret | Descripción | Repo |
|--------|-------------|------|
| `EC2_APPS_HOST` | IP pública de EC2-APPS | database |
| `EC2_APPS_USER` | Usuario SSH de EC2-APPS (ej. `ubuntu`) | database |
| `EC2_APPS_SSH_KEY` | Clave privada SSH (PEM) de EC2-APPS | database |
| `EC2_WEB_HOST` | IP pública de EC2-WEB | database |
| `EC2_WEB_USER` | Usuario SSH de EC2-WEB (ej. `ubuntu`) | database |
| `EC2_WEB_SSH_KEY` | Clave privada SSH (PEM) de EC2-WEB | database |
| `EC2_DATABASE_HOST` | IP pública de EC2-DATABASE | database |
| `EC2_DATABASE_USER` | Usuario SSH de EC2-DATABASE (ej. `ubuntu`) | database |
| `EC2_DATABASE_SSH_KEY` | Clave privada SSH (PEM) de EC2-DATABASE | database |
| `MYSQL_ROOT_PASSWORD` | Password root de MySQL | database |
| `SPRING_DATASOURCE_USERNAME` | Usuario de la aplicación en MySQL | database |
| `SPRING_DATASOURCE_PASSWORD` | Password de la aplicación en MySQL | database |
| `AZURE_AUTH_ENABLED` | `true` en producción | database |
| `AZURE_CLIENT_ID` | Client ID de la app registrada en Microsoft Entra ID | database |
| `AZURE_TENANT_ID` | Tenant ID (directorio) de Entra ID | database |
| `AZURE_APP_ID_URI` | URI de aplicación (`api://<client-id>`) | database |
| `AZURE_AD_ISSUER_URI` | `https://login.microsoftonline.com/<tenant-id>/v2.0` | database |
| `AZURE_AD_JWK_SET_URI` | `https://login.microsoftonline.com/common/discovery/v2.0/keys` | database |
| `INTERNAL_API_TOKEN` | Token compartido entre movie-service y ticket-service | database |
| `SPRING_DATASOURCE_URL` | JDBC URL hacia EC2-DATABASE | database |
| `SONAR_TOKEN` | Token de SonarCloud | database |

### Variables de GitHub (configurar en Settings → Secrets and variables → Actions → Variables)

| Variable | Descripción | Valor ejemplo |
|----------|-------------|---------------|
| `AWS_REGION` | Región AWS | `us-east-1` |
| `SNS_TOPIC_ARN` | ARN del topic SNS | `arn:aws:sns:us-east-1:430682838163:pasalapeli-events` |
| `SQS_QUEUE_URL` | URL de la cola SQS | `https://sqs.us-east-1.amazonaws.com/430682838163/pasalapeli-events-queue` |
| `SQS_DLQ_URL` | URL de la DLQ SQS | `https://sqs.us-east-1.amazonaws.com/430682838163/pasalapeli-notificaciones-dlq` |
| `KINESIS_STREAM_VENTAS` | Nombre del stream Kinesis de ventas | `pasalapeli-metrics-stream` |
| `KINESIS_STREAM_SECURITY_LOGS` | Nombre del stream Kinesis de seguridad | `pasalapeli-stream-security-logs` |
| `APP_BASE_URL` | URL base del frontend | `https://<dominio>` o `https://localhost` |
| `CORS_ALLOWED_ORIGINS` | Orígenes CORS permitidos | `*` o `https://<dominio>` |
| `EC2_DOMAIN` | Dominio propio para Let's Encrypt | `peli.midominio.cl` |
| `CERTBOT_EMAIL` | Email para Let's Encrypt | `admin@ejemplo.com` |

### Orden de despliegue recomendado

1. `pasalapeli-database` (orquestador — despliega las 3 EC2 vía `bootstrap.yml`)
2. Los demás servicios se despliegan automáticamente desde el mismo workflow (no hay workflows independientes por servicio).

### Archivos clave

| Archivo | Descripción |
|---------|-------------|
| `docker-compose.appts.yml` | Stack backend para EC2-APPS (bff, movie, ticket, notification, mysql) |
| `docker-compose.web.yml` | Stack frontend para EC2-WEB (nginx + Angular) |
| `.env.example` | Plantilla de variables (NO subir `.env` real a Git) |
| `.github/workflows/bootstrap.yml` | CI/CD: despliega en EC2-APPS, EC2-WEB, EC2-DATABASE |
| `.github/workflows/deploy.yml` | DESACTIVADO (era Terraform/EKS, arquitectura obsoleta) |
| `init.sql` | Script de creación de tablas y datos iniciales de MySQL |
| `scripts/bootstrap-ec2.sh` | Script de bootstrap de EC2 (mantenido para referencia) |
| `scripts/setup-messaging.sh` | Crea topic SNS, cola SQS, DLQ y suscripciones (idempotente) |
| `scripts/renew-certs.sh` | Renovación automática de certificados Let's Encrypt |

### Reglas de seguridad

- **Nunca subir secretos a Git**: Los valores sensibles viajan por GitHub Secrets/Variables y se inyectan en el `.env` de cada EC2 durante el despliegue.
- **Credenciales AWS**: Los contenedores en EC2-APPS usan **LabRole vía IMDSv2** (cadena por defecto del SDK de AWS). No se hardcodea `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` ni `AWS_SESSION_TOKEN`.
- **HttpPutResponseHopLimit**: Configurado a `2` en EC2-APPS para que los contenedores puedan alcanzar IMDSv2 (salto adicional desde la instancia).
- **HTTPS obligatorio**: Azure AD requiere redirect URIs HTTPS fuera de localhost. Se usa Let's Encrypt con dominio propio.

### Elementos descartados (arquitectura anterior)

- **Terraform**: Eliminado de todos los 6 repositorios. Ya no se usa.
- **EKS**: El cluster `pasalapeli-cluster` ya no forma parte del flujo activo.
- **AWS API Gateway**: Nunca se implementó. El entrypoint es el BFF detrás del proxy `/api` de Nginx en EC2-WEB.
- **S3 bucket `pasalapeli-tfstate`**: No existe en la cuenta actual (era para estado de Terraform).
- **ECR**: Las imágenes se construyen localmente en cada EC2 (`docker compose up -d --build`), no se suben a ECR.
