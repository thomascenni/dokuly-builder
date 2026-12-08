# Stage 1: Build the Frontend
FROM oven/bun:1-slim AS frontend-builder
WORKDIR /src

COPY dokuly-src/package.json dokuly-src/bun.lock* ./
RUN bun install --frozen-lockfile

COPY dokuly-src/ ./
RUN bun run build

# Stage 2: Build the Backend + Final Runtime Image
FROM python:3.11-slim-bookworm

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    DEBIAN_FRONTEND=noninteractive

WORKDIR /dokuly_image

# Install system dependencies
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
        build-essential \
        gcc \
        libpq-dev \
        nodejs \
        npm \
        poppler-utils \
        libgl1 \
        libglib2.0-0 \
        libcairo2 \
        libpango-1.0-0 \
        libpangocairo-1.0-0 \
        libgdk-pixbuf-2.0-0 \
        shared-mime-info && \
    npm install -g @tracespace/cli && \
    rm -rf /var/lib/apt/lists/*

# Install Python dependencies + Gunicorn/WhiteNoise
COPY dokuly-src/requirements.txt /dokuly_image/requirements.txt
RUN pip install --no-cache-dir -r /dokuly_image/requirements.txt gunicorn whitenoise

# Copy the Dokuly backend source code
COPY dokuly-src/dokuly /dokuly_image/dokuly

# Copy compiled frontend assets from Stage 1
COPY --from=frontend-builder /src/dokuly/frontend/static /dokuly_image/dokuly/frontend/static

WORKDIR /dokuly_image/dokuly

# Provide dummy build-time env vars and an empty .env so settings.py loads without a live DB
RUN touch /dokuly_image/.env /dokuly_image/dokuly/.env && \
    SECRET_KEY=build-placeholder \
    DJANGO_SECRET_KEY=build-placeholder \
    DEBUG=False \
    ALLOWED_HOSTS=localhost \
    POSTGRES_DB=build \
    POSTGRES_USER=build \
    POSTGRES_PASSWORD=build \
    POSTGRES_HOST=localhost \
    DB_NAME=build \
    DB_USER=build \
    DB_PASSWORD=build \
    DB_HOST=localhost \
    python manage.py collectstatic --noinput && \
    rm -f /dokuly_image/.env /dokuly_image/dokuly/.env

EXPOSE 8000

CMD ["gunicorn", "dokuly.wsgi:application", "--bind", "0.0.0.0:8000", "--workers", "3"]
