# Stage 1: Build the Frontend
FROM oven/bun:1-slim AS frontend-builder
WORKDIR /src

# Copy frontend dependency files and install
COPY dokuly-src/package.json dokuly-src/bun.lock* ./
RUN bun install --frozen-lockfile

# Copy frontend source and build production assets
COPY dokuly-src/ ./
RUN bun run build

# Stage 2: Build the Backend + Final Runtime Image
FROM python:3.11-slim-bookworm

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    DEBIAN_FRONTEND=noninteractive

WORKDIR /dokuly_image

# Install system dependencies required by Dokuly (gerber rendering, PDF/CAD tools, Postgres client)
COPY dokuly-src/debian_install_dependencies.sh /tmp/debian_install_dependencies.sh
RUN apt-get update && \
    chmod +x /tmp/debian_install_dependencies.sh && \
    /tmp/debian_install_dependencies.sh && \
    apt-get install -y --no-install-recommends nodejs npm libpq-dev gcc && \
    npm install -g @tracespace/cli && \
    rm -rf /var/lib/apt/lists/* /tmp/debian_install_dependencies.sh

# Install Python dependencies + Gunicorn for standalone production serving
COPY dokuly-src/requirements.txt /dokuly_image/requirements.txt
RUN pip install --no-cache-dir -r /dokuly_image/requirements.txt gunicorn whitenoise

# Copy the Dokuly backend source code
COPY dokuly-src/dokuly /dokuly_image/dokuly

# Copy compiled frontend assets from Stage 1 into Django's static/dist folder
# (Dokuly's vite.config.js outputs to dokuly/frontend/static/frontend or dist)
COPY --from=frontend-builder /src/dokuly/frontend/static /dokuly_image/dokuly/frontend/static

WORKDIR /dokuly_image/dokuly

# Collect all static assets (CSS/JS) so Django can serve them directly
RUN SECRET_KEY=build-placeholder python manage.py collectstatic --noinput

EXPOSE 8000

# Run migrations on startup (optional, or run separately) and start Gunicorn
CMD ["gunicorn", "dokuly.wsgi:application", "--bind", "0.0.0.0:8000", "--workers", "3"]
