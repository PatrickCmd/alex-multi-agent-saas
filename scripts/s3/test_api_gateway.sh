#!/usr/bin/env bash
set -euo pipefail

# Guide 3, Step 6 (Optional): Test the Ingestion API Gateway endpoint
# Sends 5 synthetic financial research documents through the API Gateway
# → Lambda → SageMaker → S3 Vectors pipeline.
#
# Reads ALEX_API_ENDPOINT and ALEX_API_KEY from .env (project root).
# Override with env vars if desired:
#   ALEX_API_ENDPOINT=https://... ALEX_API_KEY=xxx ./scripts/s3/test_api_gateway.sh

PROJECT_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
ENV_FILE="${PROJECT_ROOT}/.env"

# --- Load .env if present (ALEX_API_ENDPOINT, ALEX_API_KEY) ---
if [ -f "${ENV_FILE}" ]; then
    # shellcheck disable=SC1090
    set -a
    . "${ENV_FILE}"
    set +a
fi

: "${ALEX_API_ENDPOINT:?ALEX_API_ENDPOINT not set — add it to .env or export it}"
: "${ALEX_API_KEY:?ALEX_API_KEY not set — add it to .env or export it}"

echo "=== Testing Ingestion API Gateway ==="
echo "Endpoint: ${ALEX_API_ENDPOINT}"
echo "API Key:  ${ALEX_API_KEY:0:6}…(hidden)"
echo ""

# --- 5 synthetic financial research documents ---
DOCS=(
'{
  "text": "Apple Inc. (AAPL) posted record Q2 services revenue driven by App Store and iCloud subscriptions. Management guided to double-digit services growth, citing expanding installed base and AI-powered features in iOS 18. Hardware margins expanded on favorable component pricing.",
  "metadata": {
    "ticker": "AAPL",
    "company_name": "Apple Inc.",
    "sector": "Technology",
    "topic": "earnings",
    "source": "synthetic_research",
    "sentiment": "positive"
  }
}'
'{
  "text": "Microsoft Corporation (MSFT) Azure cloud revenue accelerated to 33% YoY, outpacing AWS, as enterprise adoption of OpenAI-powered Copilot services ramped. Operating margins expanded 180bps despite elevated AI infrastructure capex. Management sees AI inference workloads as a durable growth driver.",
  "metadata": {
    "ticker": "MSFT",
    "company_name": "Microsoft Corporation",
    "sector": "Technology",
    "topic": "cloud_ai",
    "source": "synthetic_research",
    "sentiment": "positive"
  }
}'
'{
  "text": "JPMorgan Chase (JPM) net interest income declined 4% QoQ as deposit betas normalized and loan growth softened. Credit card charge-off rates ticked up to 3.5%, though still below historical averages. CEO flagged caution on commercial real estate exposure in office sector.",
  "metadata": {
    "ticker": "JPM",
    "company_name": "JPMorgan Chase & Co.",
    "sector": "Financials",
    "topic": "banking",
    "source": "synthetic_research",
    "sentiment": "mixed"
  }
}'
'{
  "text": "Eli Lilly (LLY) reported blockbuster Mounjaro and Zepbound sales totaling $5.2B in the quarter, driven by expanded insurance coverage and manufacturing capacity increases. The GLP-1 franchise is expected to exceed $30B annualized by late 2026, with new oral formulation in Phase 3 trials.",
  "metadata": {
    "ticker": "LLY",
    "company_name": "Eli Lilly and Company",
    "sector": "Healthcare",
    "topic": "pharmaceuticals",
    "source": "synthetic_research",
    "sentiment": "positive"
  }
}'
'{
  "text": "Exxon Mobil (XOM) upstream production rose 12% YoY on Guyana and Permian Basin ramp, though realized oil prices declined 6%. The Pioneer Natural Resources integration is tracking ahead of synergy targets. Buybacks paced at $5B per quarter with dividend yield near 3.5%.",
  "metadata": {
    "ticker": "XOM",
    "company_name": "Exxon Mobil Corporation",
    "sector": "Energy",
    "topic": "oil_gas",
    "source": "synthetic_research",
    "sentiment": "neutral"
  }
}'
)

SUCCESS=0
FAILED=0

for i in "${!DOCS[@]}"; do
    N=$((i + 1))
    PAYLOAD="${DOCS[$i]}"
    TICKER=$(echo "${PAYLOAD}" | python3 -c "import sys, json; print(json.load(sys.stdin)['metadata']['ticker'])")

    echo "--- [${N}/5] Ingesting ${TICKER} ---"

    HTTP_CODE=$(curl -sS -o /tmp/alex_api_response.json -w "%{http_code}" \
        -X POST "${ALEX_API_ENDPOINT}" \
        -H "x-api-key: ${ALEX_API_KEY}" \
        -H "Content-Type: application/json" \
        -d "${PAYLOAD}")

    RESPONSE=$(cat /tmp/alex_api_response.json)

    if [ "${HTTP_CODE}" = "200" ] || [ "${HTTP_CODE}" = "201" ]; then
        echo "  ✓ HTTP ${HTTP_CODE}"
        if command -v jq >/dev/null 2>&1; then
            echo "  ${RESPONSE}" | jq -c '.'
        else
            echo "  ${RESPONSE}"
        fi
        SUCCESS=$((SUCCESS + 1))
    else
        echo "  ✗ HTTP ${HTTP_CODE}"
        echo "  ${RESPONSE}"
        FAILED=$((FAILED + 1))
    fi
    echo ""
done

echo "=== Summary ==="
echo "Succeeded: ${SUCCESS}/5"
echo "Failed:    ${FAILED}/5"
echo ""
echo "Next: run backend/ingest/test_search_s3vectors.py to query the indexed documents."

rm -f /tmp/alex_api_response.json

if [ "${FAILED}" -gt 0 ]; then
    exit 1
fi
