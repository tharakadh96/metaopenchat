#!/bin/bash
set -e

EXTERNAL_HOST="${EXTERNAL_HOST:-metachatopen.metarealm.com}"
DB_HOST="${DB_HOST:-postgres}"
DB_PORT="${DB_PORT:-5432}"
DB_NAME="${DB_NAME:-zulip}"
DB_USER="${DB_USER:-zulip}"
DB_PASSWORD="${DB_PASSWORD:-zulip}"
REDIS_HOST="${REDIS_HOST:-redis}"
MEMCACHED_HOST="${MEMCACHED_HOST:-memcached}"
RABBITMQ_HOST="${RABBITMQ_HOST:-rabbitmq}"
RABBITMQ_USER="${RABBITMQ_USER:-zulip}"
RABBITMQ_PASSWORD="${RABBITMQ_PASSWORD:-zulip}"

echo "==> Waiting for PostgreSQL..."
until pg_isready -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -q; do
    sleep 1
done
echo "==> PostgreSQL is ready."

echo "==> Waiting for Redis..."
until redis-cli -h "$REDIS_HOST" ping > /dev/null 2>&1; do
    sleep 1
done
echo "==> Redis is ready."

# Write pgpass for passwordless psql
cat > ~/.pgpass << EOF
$DB_HOST:$DB_PORT:*:$DB_USER:$DB_PASSWORD
EOF
chmod 600 ~/.pgpass

export PGPASSWORD="$DB_PASSWORD"

# Run database migrations
echo "==> Running migrations..."
EXTERNAL_HOST="$EXTERNAL_HOST" \
    .venv/bin/python manage.py migrate --settings=zproject.settings --noinput

# Create realm if it doesn't exist
echo "==> Setting up realm..."
EXTERNAL_HOST="$EXTERNAL_HOST" \
    .venv/bin/python manage.py shell -c "
from zerver.models import Realm
from zerver.actions.create_realm import do_create_realm
from zerver.models.users import get_system_bot
from django.conf import settings

# Create internal realm if missing
try:
    do_create_realm('zulipinternal', 'System bot realm')
    print('Created internal realm')
except Exception:
    pass

# Create main realm if missing
try:
    do_create_realm('metaopenchat', 'metaopenchat')
    print('Created metaopenchat realm')
except Exception:
    print('metaopenchat realm already exists')
" --settings=zproject.settings 2>/dev/null || true

# Create admin user if not exists
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@metarealm.com}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-Admin123!}"

EXTERNAL_HOST="$EXTERNAL_HOST" \
    .venv/bin/python manage.py shell -c "
from zerver.models import Realm, UserProfile
from zerver.actions.create_user import do_create_user
realm = Realm.objects.filter(string_id='metaopenchat').first()
if realm and not UserProfile.objects.filter(realm=realm, is_bot=False).exists():
    do_create_user(
        email='$ADMIN_EMAIL',
        password='$ADMIN_PASSWORD',
        realm=realm,
        full_name='Admin',
        role=UserProfile.ROLE_REALM_OWNER,
        acting_user=None,
    )
    print('Admin user created: $ADMIN_EMAIL')
" --settings=zproject.settings 2>/dev/null || true

echo "==> Starting metaopenchat server..."
exec EXTERNAL_HOST="$EXTERNAL_HOST" \
    tools/run-dev --interface='' --streamlined
