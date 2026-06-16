FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive
ENV PYTHONUNBUFFERED=1
ENV PYTHONDONTWRITEBYTECODE=1

# System dependencies
RUN apt-get update && apt-get install -y --no-install-recommends \
    curl wget git ca-certificates gnupg apt-transport-https \
    build-essential gcc g++ make \
    python3 python3-dev python3-pip python3-venv \
    libpq-dev libmemcached-dev zlib1g-dev libjpeg-dev \
    libfreetype6-dev libssl-dev libffi-dev libldap2-dev \
    libyaml-dev libxml2-dev libxslt1-dev libsasl2-dev \
    pkg-config gettext supervisor memcached redis-tools \
    libvips-dev libmagickwand-dev libicu-dev \
    libxmlsec1-dev libxmlsec1-openssl xmlsec1 \
    libgdk-pixbuf2.0-dev libcairo2-dev \
    && rm -rf /var/lib/apt/lists/*

# Install Node.js 20
RUN curl -fsSL https://deb.nodesource.com/setup_20.x | bash - \
    && apt-get install -y nodejs \
    && rm -rf /var/lib/apt/lists/*

# Install pnpm
RUN npm install -g pnpm@9

# Install uv (fast Python package manager used by Zulip)
RUN curl -LsSf https://astral.sh/uv/install.sh | sh
ENV PATH="/root/.local/bin:$PATH"

WORKDIR /app

# Copy dependency files first (for layer caching)
COPY pyproject.toml uv.lock pnpm-lock.yaml pnpm-workspace.yaml package.json ./

# Install Python dependencies
RUN uv sync --frozen --no-managed-python

# Install Node dependencies
RUN pnpm install --frozen-lockfile

# Copy full application source
COPY . .

# Build frontend assets
RUN .venv/bin/python tools/webpack --production --quiet

# Compile translations
RUN .venv/bin/python manage.py compilemessages --settings=zproject.settings 2>/dev/null || true

# Build emoji
RUN mkdir -p /srv/zulip-emoji-cache && \
    .venv/bin/python tools/setup/emoji/build_emoji 2>/dev/null || true

# Create required directories
RUN mkdir -p \
    var/log \
    var/run \
    var/uploads \
    var/uploads/avatars \
    var/uploads/files \
    var/locks \
    var/log/queue_error \
    var/log/queue_stats

COPY docker/entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

EXPOSE 4010

ENTRYPOINT ["/entrypoint.sh"]
