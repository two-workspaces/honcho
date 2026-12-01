# Honcho's own image, pinned to a release (upstream's :latest has shipped broken migrations).
# The wrapper adds what Railway needs: one image for the API and the deriver worker
# (HONCHO_ROLE picks which), migrations on start under Honcho's own lock, the admin key
# printed to the deploy logs, an OpenRouter shortcut, and a notice page instead of a
# crash loop when the database or LLM key is missing or wrong.
FROM ghcr.io/plastic-labs/honcho:v3.6.2

COPY --chown=app:app --chmod=0755 railway/ /app/railway/
ENTRYPOINT ["/app/railway/entrypoint.sh"]
CMD []
