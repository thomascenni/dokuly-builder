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

# Create entrypoint script to collect static files, run migrations, and seed superuser at startup
RUN printf '#!/bin/sh\n\
set -e\n\
python manage.py collectstatic --noinput\n\
python manage.py migrate --noinput\n\
if [ -n "$DJANGO_SUPERUSER_USERNAME" ] && [ -n "$DJANGO_SUPERUSER_PASSWORD" ]; then\n\
  python manage.py createsuperuser --noinput --email "${DJANGO_SUPERUSER_EMAIL:-admin@example.com}" || true\n\
fi\n\
exec "$@"\n' > /entrypoint.sh && \
    chmod +x /entrypoint.sh

EXPOSE 8000

ENTRYPOINT ["/entrypoint.sh"]
CMD ["gunicorn", "dokuly.wsgi:application", "--bind", "0.0.0.0:8000", "--workers", "3"]
