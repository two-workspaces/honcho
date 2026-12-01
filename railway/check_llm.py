"""Check the LLM key before Honcho starts. Exit 1 with a message when no key is set or the
provider rejects it; exit 0 (possibly with a warning) otherwise, including when the
provider can't be reached, so an outage at boot doesn't take Honcho down."""
import os
import sys
import urllib.error
import urllib.request

openai_key = os.environ.get("LLM_OPENAI_API_KEY", "").strip()
anthropic_key = os.environ.get("LLM_ANTHROPIC_API_KEY", "").strip()
gemini_key = os.environ.get("LLM_GEMINI_API_KEY", "").strip()

if not (openai_key or anthropic_key or gemini_key):
    print("No LLM key is set. Put an OpenAI key in LLM_OPENAI_API_KEY on the Honcho service "
          "(or an OpenRouter key there plus LLM_OPENAI_BASE_URL=https://openrouter.ai/api/v1), then redeploy.")
    sys.exit(1)


def probe(url, headers):
    req = urllib.request.Request(url, headers={**headers, "User-Agent": "honcho-railway"})
    try:
        with urllib.request.urlopen(req, timeout=15) as r:
            return r.status
    except urllib.error.HTTPError as e:
        return e.code
    except Exception as e:  # network trouble: don't block the start
        return f"unreachable ({e.__class__.__name__})"


checks = []
if openai_key:
    base = (os.environ.get("LLM_OPENAI_BASE_URL") or "https://api.openai.com/v1").rstrip("/")
    # OpenRouter lists models without a key, so ask about the key itself there.
    url = base + ("/key" if "openrouter.ai" in base else "/models")
    checks.append(("LLM_OPENAI_API_KEY", url, {"Authorization": f"Bearer {openai_key}"}))
if anthropic_key:
    base = (os.environ.get("LLM_ANTHROPIC_BASE_URL") or "https://api.anthropic.com").rstrip("/")
    checks.append(("LLM_ANTHROPIC_API_KEY", base + "/v1/models",
                   {"x-api-key": anthropic_key, "anthropic-version": "2023-06-01"}))

warnings = []
for name, url, headers in checks:
    status = probe(url, headers)
    if status in (401, 403):
        print(f"The provider rejected {name} (HTTP {status} from {url.split('/')[2]}). "
              "Paste a valid key on the Honcho service and redeploy.")
        sys.exit(1)
    if status != 200:
        warnings.append(f"could not confirm {name}: {url.split('/')[2]} answered {status}")
print("; ".join(warnings))
