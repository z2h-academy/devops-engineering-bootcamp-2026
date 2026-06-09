# Lab 01: FastAPI + PostgreSQL con Docker Compose

## Duración estimada: 45-60 minutos

---

## 🎯 Objetivos

Este lab pone en práctica los conceptos de Docker vistos en el nivel 0:

- Construir imágenes con **Dockerfile multi-stage** y buenas prácticas
- Orquestar múltiples servicios con **Docker Compose**
- Usar **redes explícitas** para segmentar servicios
- Persistir datos con **named volumes**
- Definir **healthchecks** con dependencias condicionales
- Aplicar **restart policies** para resiliencia
- Debuggear con `docker logs`, `inspect`, `exec`, `stats`

---

## 📁 Estructura del proyecto

```
lab-01-api-db/
├── README.md                    # Esta guía
├── docker-compose.yml           # Orquestación de servicios
├── .env.example                 # Variables de entorno (template)
├── api/
│   ├── Dockerfile               # Multi-stage build
│   ├── requirements.txt         # Dependencias Python
│   └── app/
│       ├── main.py              # FastAPI con endpoints CRUD
│       ├── database.py          # Conexión a PostgreSQL
│       ├── models.py            # Modelo SQLAlchemy
│       └── schemas.py           # Schemas Pydantic
└── scripts/
    ├── setup.sh                 # Deploy automático
    ├── validate.sh              # Pruebas de endpoints
    └── cleanup.sh               # Destruir stack
```

---

## 🧱 Paso 1: Entender el Dockerfile

El `api/Dockerfile` usa **multi-stage build** para mantener la imagen final pequeña:

```dockerfile
FROM python:3.12-slim AS builder
RUN python -m venv /opt/venv
ENV PATH="/opt/venv/bin:$PATH"
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
```

**Etapa 1 (builder)**: parte de `python:3.12-slim`. `python -m venv /opt/venv` crea un entorno virtual aislado en `/opt/venv`. `ENV PATH="/opt/venv/bin:$PATH"` asegura que pip instale los paquetes dentro del virtualenv. `pip install` descarga FastAPI, uvicorn, psycopg2 y SQLAlchemy. Esta etapa pesa ~300MB pero nunca llega a producción.

```dockerfile
FROM python:3.12-slim AS runner
RUN adduser --disabled-password --no-create-home appuser
COPY --from=builder --chown=appuser:appuser /opt/venv /opt/venv
WORKDIR /app
COPY --chown=appuser:appuser ./app ./app
USER appuser
ENV PATH="/opt/venv/bin:$PATH"
```

**Etapa 2 (runner)**: arranca desde la misma imagen base limpia (~120MB). `COPY --from=builder --chown=appuser:appuser /opt/venv /opt/venv` extrae solo el virtualenv con los paquetes instalados, pero cambia el dueño a `appuser`. Sin `--chown`, los archivos pertenecerían a root y `appuser` no podría ejecutar los binarios. `RUN adduser` crea un usuario no root. `USER appuser` ejecuta la app sin privilegios — si alguien compromete el contenedor, no tiene acceso root. `ENV PATH` expone los binarios del virtualenv (uvicorn, etc.).

```dockerfile
HEALTHCHECK --interval=30s --timeout=5s --retries=3 \
  CMD python -c "import urllib.request; urllib.request.urlopen('http://localhost:8000/health')"
```

**HEALTHCHECK**: cada 30s Docker ejecuta el comando. Si el endpoint `/health` no responde HTTP 200 en 5s durante 3 intentos seguidos, el contenedor se marca como `unhealthy`. Los orquestadores pueden usar esto para reemplazar contenedores caídos.

```dockerfile
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
```

`CMD` en formato JSON (exec form) para que uvicorn reciba señales SIGTERM correctamente.

---

## 📋 Paso 2: Entender docker-compose.yml

```yaml
services:

  api:
    build: ./api
    ports:
      - "8000:8000"
    env_file: .env
    depends_on:
      db:
        condition: service_healthy
    networks:
      - backend
    restart: unless-stopped
```

`api` es nuestro servicio principal. `build: ./api` construye la imagen desde el Dockerfile en esa carpeta. `ports: ["8000:8000"]` expone la API en localhost. `env_file: .env` carga variables de entorno. `depends_on` con `condition: service_healthy` hace que la API espere a que PostgreSQL pase su healthcheck antes de arrancar. `restart: unless-stopped` lo reinicia si falla, pero respeta un `docker stop` manual.

```yaml
  db:
    image: postgres:16-alpine
    restart: unless-stopped
    volumes:
      - postgres-data:/var/lib/postgresql/data
    networks:
      - backend
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U appuser -d appdb"]
      interval: 5s
      timeout: 5s
      retries: 5
```

`db` usa `postgres:16-alpine` (~80MB). `volumes: postgres-data:/var/lib/postgresql/data` monta un **named volume** que persiste los datos aunque el contenedor se elimine. El healthcheck usa `pg_isready`, un comando nativo de PostgreSQL que verifica si la base acepta conexiones — más eficiente que un HTTP request.

```yaml
volumes:
  postgres-data:

networks:
  backend:
```

`volumes:` declara los volúmenes. `postgres-data:` usa el driver local por defecto. `networks: backend:` crea un bridge personalizado con DNS por nombre. La API se conecta a PostgreSQL usando el nombre del servicio `db` — Docker resuelve `db` a la IP del contenedor de PostgreSQL automáticamente.

---

## 🚀 Paso 3: Desplegar el stack

Copia el template de variables:

```bash
cp .env.example .env
```

Inicia los servicios:

```bash
docker compose up -d
```

`-d` corre en segundo plano (detached). Docker construye la imagen de la API, descarga PostgreSQL, crea la red y los volúmenes, e inicia los contenedores en orden respetando dependencias.

Verifica el estado:

```bash
docker compose ps
```

Deberías ver ambos servicios `running`. La API debería mostrar `healthy` y PostgreSQL también.

```bash
docker ps
```

Muestra los contenedores con sus puertos, estados y healthchecks.

---

## ❤️ Paso 4: Verificar healthchecks

Los healthchecks corren automáticamente. Puedes ver el estado detallado:

```bash
docker inspect api --format '{{.State.Health.Status}}'
```

Debe devolver `healthy`. Si devuelve `starting` espera unos segundos más.

Revisa los logs del healthcheck:

```bash
docker inspect api --format '{{json .State.Health}}' | python -m json.tool
```

Muestra el historial de chequeos con código de salida, salida y timestamps.

---

## 🌐 Paso 5: Probar la API

**Healthcheck:**

```bash
curl http://localhost:8000/health
```

Respuesta esperada: `{"status":"ok"}`

**Crear un item (POST):**

```bash
curl -s -X POST http://localhost:8000/items \
  -H "Content-Type: application/json" \
  -d '{"name": "Docker lab", "description": "Primer item"}'
```

Respuesta esperada: el objeto creado con `id`, `name`, `description`, `created_at`.

**Listar items (GET):**

```bash
curl -s http://localhost:8000/items | python -m json.tool
```

Muestra todos los items en formato JSON legible.

**Obtener item por ID:**

```bash
curl -s http://localhost:8000/items/1 | python -m json.tool
```

**Eliminar item (DELETE):**

```bash
curl -s -o /dev/null -w "%{http_code}" -X DELETE http://localhost:8000/items/1
```

Respuesta esperada: `204` (sin contenido).

**Usa el script de validación automática:**

```bash
./scripts/validate.sh
```

---

## 💾 Paso 6: Validar persistencia de datos

Los datos deben sobrevivir aunque el contenedor de PostgreSQL se elimine.

Crea un par de items:

```bash
curl -s -X POST http://localhost:8000/items \
  -H "Content-Type: application/json" \
  -d '{"name": "Persistente", "description": "Este dato debe sobrevivir"}'
```

Ahora destruye PostgreSQL deliberadamente:

```bash
docker compose stop db
```

La API dejará de responder. Verifica:

```bash
curl http://localhost:8000/items
# Error: no se puede conectar a la base de datos
```

Levanta PostgreSQL de nuevo:

```bash
docker compose start db
```

Espera a que pase el healthcheck y la API se recupere automáticamente (por `restart: unless-stopped`).

Verifica que los datos siguen ahí:

```bash
curl -s http://localhost:8000/items | python -m json.tool
```

Los items creados antes del stop siguen existiendo. El named volume `postgres-data` persistió los datos en el host.

---

## 🔍 Paso 7: Debugging con Docker

### Logs

```bash
# Logs de la API en tiempo real
docker logs -f api

# Últimas 20 líneas de PostgreSQL
docker logs --tail 20 db

# Logs con timestamps
docker logs -t api
```

### Inspeccionar configuración

```bash
# IP del contenedor API (en la red backend)
docker inspect api --format '{{(index .NetworkSettings.Networks "lab-01-api-db_backend").IPAddress}}'

# Red a la que pertenece
docker inspect api --format '{{json .NetworkSettings.Networks}}' | python -m json.tool

# Variables de entorno
docker inspect api --format '{{json .Config.Env}}' | python -m json.tool
```

### Estadísticas de recursos

```bash
# Todas las métricas en vivo
docker stats

# Una sola medición (sin stream)
docker stats api --no-stream
```

### Ejecutar comandos dentro del contenedor

```bash
# Shell interactiva dentro de la API
docker exec -it api sh

# Consultar la base desde PostgreSQL (sin entrar)
docker exec -it db psql -U appuser -d appdb -c "SELECT * FROM items;"
```

---

## 🧹 Paso 8: Limpiar

```bash
# Detener y eliminar contenedores y redes
docker compose down

# Lo mismo + eliminar volúmenes (borra los datos)
docker compose down -v
```

Usa el script:

```bash
./scripts/cleanup.sh
```

---

## 🧪 Ejercicios adicionales

1. **Escalar**: modifica `docker-compose.yml` para agregar un segundo servicio `api-v2` que use un Dockerfile diferente y corra en otro puerto (8001).

2. **Profiles**: agrega un servicio `redis` con `profiles: ["cache"]` y ejecuta `docker compose --profile cache up -d`.

3. **Logging driver**: cambia el logging driver de la API a `journald` y verifica los logs con `journalctl`.

4. **Limites de recursos**: agrega `deploy.resources.limits` a la API para limitar CPU a 0.5 y memoria a 256MB.

---

## 💡 Preguntas de reflexión

1. ¿Por qué separar la red `backend` en lugar de usar el bridge por defecto?

2. ¿Qué pasaría si `depends_on` no usara `condition: service_healthy`? ¿Arrancaría la API antes que PostgreSQL?

3. ¿Por qué es importante usar un usuario no root dentro del contenedor?

4. ¿Cuál es la diferencia entre `docker compose down` y `docker compose down -v`?

5. En el Dockerfile multi-stage, ¿qué ventaja tiene separar builder y runner?

---

## ✅ Criterios de éxito

|Criterio|Cómo validar|
|---|---|
|API responde|`curl localhost:8000/health` → `{"status":"ok"}`|
|CRUD funcional|POST/GET items funcionan|
|Persistencia|Datos sobreviven a `docker compose stop/start db`|
|Healthchecks|`docker inspect api` muestra `"Status": "healthy"`|
|No root|`docker exec api whoami` → `appuser`|
|Red aislada|Los contenedores solo se ven en la red `backend`|
