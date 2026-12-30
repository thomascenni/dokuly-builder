# Stage 1: Build the Frontend
FROM oven/bun:1-slim AS frontend-builder
WORKDIR /src

COPY dokuly-src/package.json dokuly-src/bun.lock* ./
RUN bun install --frozen-lockfile

COPY dokuly-src/ ./
RUN bun run build

# Stage 2: Build the Backend + Final Runtime Image
FROM python:3.12-slim-bookworm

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
RUN sed -i 's/^numpy==1[.]24[.]1$/numpy==1.26.4/' /dokuly_image/requirements.txt && \
    pip install --no-cache-dir -r /dokuly_image/requirements.txt gunicorn whitenoise

# Copy the Dokuly backend source code
COPY dokuly-src/dokuly /dokuly_image/dokuly

# Copy compiled frontend assets from Stage 1
COPY --from=frontend-builder /src/dokuly/frontend/static /dokuly_image/dokuly/frontend/static

# Respect DEBUG env var even when DJANGO_LOCAL_SERVER=1 and enable WhiteNoise to serve static files when DEBUG=False
RUN printf '\nimport os\nDEBUG = os.environ.get("DEBUG", "False").lower() in ("true", "1", "yes")\nif "whitenoise.middleware.WhiteNoiseMiddleware" not in MIDDLEWARE:\n    MIDDLEWARE.insert(1, "whitenoise.middleware.WhiteNoiseMiddleware")\n' >> /dokuly_image/dokuly/dokuly/settings.py

# Allow standalone container to serve uploaded media files at settings.MEDIA_URL even when DEBUG=False
RUN printf '\nfrom django.conf import settings\nfrom django.urls import re_path\nfrom django.views.static import serve\nmedia_prefix = settings.MEDIA_URL.lstrip("/")\nurlpatterns += [re_path(rf"^{media_prefix}(?P<path>.*)$", serve, {"document_root": settings.MEDIA_ROOT})]\n' >> /dokuly_image/dokuly/dokuly/urls.py

WORKDIR /dokuly_image/dokuly

# Create idempotent entrypoint script (no error logs on container restarts)
RUN cat <<'EOF' > /entrypoint.sh
#!/bin/sh
set -e
python manage.py collectstatic --noinput
python manage.py migrate --noinput
if [ -n "$DJANGO_SUPERUSER_USERNAME" ] && [ -n "$DJANGO_SUPERUSER_PASSWORD" ]; then
  python manage.py shell <<PYEOF
import os
from django.contrib.auth import get_user_model
from profiles.models import Profile
from organizations.models import Organization

User = get_user_model()
username = os.environ["DJANGO_SUPERUSER_USERNAME"]
password = os.environ["DJANGO_SUPERUSER_PASSWORD"]
email = os.environ.get("DJANGO_SUPERUSER_EMAIL", "admin@example.com")

org = Organization.objects.first()
if not org:
    org = Organization.objects.create(name=os.environ.get("DOKULY_ORG_NAME", "Default Organization"))

u, created = User.objects.get_or_create(
    username=username,
    defaults={"email": email, "is_staff": True, "is_superuser": True}
)
if created:
    u.set_password(password)
    u.save()
    print(f"Superuser '{username}' created.")

p, _ = Profile.objects.get_or_create(
    user=u,
    defaults={"role": "Owner", "first_name": username, "last_name": "Admin"}
)
if p.organization_id != org.id:
    p.organization_id = org.id
    p.save()
PYEOF
fi
exec "$@"
EOF
RUN chmod +x /entrypoint.sh

EXPOSE 8000

ENTRYPOINT ["/entrypoint.sh"]
CMD ["gunicorn", "dokuly.wsgi:application", "--bind", "0.0.0.0:8000", "--workers", "3"]
