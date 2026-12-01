#!/bin/bash
# Starts the Honcho API (HONCHO_ROLE=api) or the deriver worker (HONCHO_ROLE=deriver).
set -uo pipefail
cd /app
ROLE="${HONCHO_ROLE:-api}"
PY=/app/.venv/bin/python
export PORT="${PORT:-8000}"

# Railway passes variables left blank in the template as empty strings, and Honcho reads
# an empty LLM_OPENAI_BASE_URL as a real (broken) URL. Treat empty as unset.
while IFS= read -r v; do [ -z "${!v}" ] && unset "$v"; done < <(compgen -e)

# Never crash-loop on a configuration problem: the API serves a page saying what to fix
# (and answers /health so the deploy settles), the deriver idles with the same message.
notice() {
  echo "==> Honcho is not running: $1" >&2
  if [ "$ROLE" = api ]; then
    exec "$PY" /app/railway/notice.py "$1"
  fi
  echo "==> The deriver waits until this is fixed; redeploy it afterwards." >&2
  exec sleep infinity
}

[ -n "${DB_CONNECTION_URI:-}" ] || notice "DB_CONNECTION_URI is empty. It should point at the Postgres service (postgresql+psycopg://...)."
case "$DB_CONNECTION_URI" in
  postgres://*)   export DB_CONNECTION_URI="postgresql+psycopg://${DB_CONNECTION_URI#postgres://}" ;;
  postgresql://*) export DB_CONNECTION_URI="postgresql+psycopg://${DB_CONNECTION_URI#postgresql://}" ;;
esac

if [ "$ROLE" = deriver ]; then
  :  # the deriver serves nothing, so auth settings don't apply to it
elif [ "${AUTH_USE_AUTH:-false}" = true ]; then
  secret="${AUTH_JWT_SECRET:-}"
  if [ "${#secret}" -lt 32 ]; then
    notice "AUTH_USE_AUTH is on but AUTH_JWT_SECRET is missing or shorter than 32 characters. Set a long random value on the Honcho service."
  fi
else
  echo "==> WARNING: AUTH_USE_AUTH is off, so anyone who finds this URL can read and write every workspace." >&2
fi

# OpenRouter or another OpenAI-compatible endpoint: Honcho's embeddings ignore the global
# LLM_OPENAI_BASE_URL and every feature names its own model, so fill those in from one place.
if [ -n "${LLM_OPENAI_BASE_URL:-}" ]; then
  export EMBEDDING_MODEL_CONFIG__OVERRIDES__BASE_URL="${EMBEDDING_MODEL_CONFIG__OVERRIDES__BASE_URL:-$LLM_OPENAI_BASE_URL}"
  case "$LLM_OPENAI_BASE_URL" in
    *openrouter.ai*)
      export LLM_MODEL="${LLM_MODEL:-openai/gpt-5.4-mini}"
      export EMBEDDING_MODEL_CONFIG__MODEL="${EMBEDDING_MODEL_CONFIG__MODEL:-openai/text-embedding-3-small}" ;;
  esac
fi
if [ -n "${LLM_MODEL:-}" ]; then
  for v in DERIVER_MODEL_CONFIG__MODEL SUMMARY_MODEL_CONFIG__MODEL \
           DREAM_DEDUCTION_MODEL_CONFIG__MODEL DREAM_INDUCTION_MODEL_CONFIG__MODEL \
           DIALECTIC_LEVELS__minimal__MODEL_CONFIG__MODEL DIALECTIC_LEVELS__low__MODEL_CONFIG__MODEL \
           DIALECTIC_LEVELS__medium__MODEL_CONFIG__MODEL DIALECTIC_LEVELS__high__MODEL_CONFIG__MODEL \
           DIALECTIC_LEVELS__max__MODEL_CONFIG__MODEL; do
    [ -n "${!v:-}" ] || export "$v=$LLM_MODEL"
  done
fi

# A missing or rejected key would only show up later as failed background work.
msg=$("$PY" /app/railway/check_llm.py) || notice "$msg"
[ -n "$msg" ] && echo "==> $msg" >&2

# Migrations: Honcho takes an advisory lock, so the API and the deriver can both run them.
# Retry while Postgres is still starting.
for i in $(seq 1 30); do
  out=$("$PY" scripts/provision_db.py 2>&1) && { echo "$out" | tail -n 3; break; }
  if [ "$i" = 30 ]; then
    echo "$out" | tail -n 30 >&2
    notice "The database could not be set up after 30 tries; the last error is in the deploy logs above."
  fi
  echo "==> Database not ready yet ($i/30), retrying in 5 s: $(echo "$out" | tail -n 1)" >&2
  sleep 5
done

if [ "$ROLE" = deriver ]; then
  echo "==> Starting the Honcho deriver (background memory worker)"
  exec "$PY" -m src.deriver
fi

if [ "${AUTH_USE_AUTH:-false}" = true ]; then
  key=$("$PY" -c 'from src.security import create_admin_jwt; print(create_admin_jwt())' 2>/dev/null)
  echo "==> Honcho admin key (send it as 'Authorization: Bearer <key>'; it changes only if AUTH_JWT_SECRET does):"
  echo "    $key"
  echo "==> Mint narrower keys with POST /v3/keys?workspace_id=... using the admin key."
fi
echo "==> Starting the Honcho API on port $PORT"
if [ "${API_WORKERS:-1}" -gt 1 ] 2>/dev/null; then
  exec /app/.venv/bin/fastapi run --host 0.0.0.0 --port "$PORT" --workers "$API_WORKERS" src/main.py
fi
exec "$PY" /app/railway/serve.py
