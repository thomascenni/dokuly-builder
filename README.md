# Dokuly Standalone Builder & Deployment

This repository builds a standalone Docker image of [Dokuly](https://github.com/Dokuly-PLM/dokuly) containing both the compiled React/Vite frontend and the Django/Gunicorn backend—without bundled Nginx or PostgreSQL services.

Prebuilt images are published automatically via GitHub Actions to:
`ghcr.io/thomascenni/dokuly:latest`

---

## Quick Start

### 1. Create the `.env` file and generate a Secret Key

Before running Docker Compose, create a `.env` file in the same directory as your `docker-compose.yml` and generate a cryptographically secure `DJANGO_SECRET_KEY`.

Run the following command in your terminal to generate `.env` automatically:

```bash
cat <<EOF > .env
DJANGO_SECRET_KEY=\$(openssl rand -base64 48 | tr -d '\n')
POSTGRES_DB=DokulyOSS
POSTGRES_USER=postgres
POSTGRES_PASSWORD=\$(openssl rand -base64 24 | tr -d '\n')
ALLOWED_HOSTS=localhost,127.0.0.1
DJANGO_LOCAL_SERVER=1
EOF
```

#### Alternative ways to generate a secret key manually:
* **Using Python:**
  ```bash
  python3 -c 'import secrets; print(secrets.token_urlsafe(50))'
  ```
* **Using OpenSSL:**
  ```bash
  openssl rand -hex 32
  ```

*(Note: If you plan to access Dokuly from a custom domain or server IP, add it to `ALLOWED_HOSTS` in `.env`, separated by commas—for example: `ALLOWED_HOSTS=localhost,127.0.0.1,https://example.com`.)*

---

### 2. Run Database Migrations (First Launch)

Initialize the PostgreSQL database schema before starting the application:

```bash
docker compose run --rm dokuly python manage.py migrate
```

### 3. Start Dokuly

Launch the containers in the background:

```bash
docker compose up -d
```

Dokuly will be available at `http://localhost:8000` (or behind your external reverse proxy).

---

## Updating to a Newer Version

1. Trigger the **Build Standalone Dokuly Image** workflow in the **Actions** tab of this repository (or wait for the weekly scheduled build).
2. Pull the updated image and apply any new database migrations:
   ```bash
   docker compose pull
   docker compose run --rm dokuly python manage.py migrate
   docker compose up -d
   ```
