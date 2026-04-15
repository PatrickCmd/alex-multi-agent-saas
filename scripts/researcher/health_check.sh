#!/usr/bin/env bash
set -euo pipefail

# Guide 4: Test Health Check
# Resolves the alex-researcher App Runner service URL and curls its /health
# endpoint. Pretty-prints with jq if available.

AWS_PROFILE="aiengineer"
SERVICE_NAME="${SERVICE_NAME:-alex-researcher}"
AWS_REGION="${AWS_REGION:-$(aws configure get region --profile "${AWS_PROFILE}")}"

echo "=== Alex Researcher Health Check ==="
echo "Profile: ${AWS_PROFILE}"
echo "Region:  ${AWS_REGION}"
echo "Service: ${SERVICE_NAME}"
echo ""

# --- Resolve service ARN ---
SERVICE_ARN=$(aws apprunner list-services \
    --profile "${AWS_PROFILE}" \
    --region "${AWS_REGION}" \
    --query "ServiceSummaryList[?ServiceName=='${SERVICE_NAME}'].ServiceArn | [0]" \
    --output text)

if [ -z "${SERVICE_ARN}" ] || [ "${SERVICE_ARN}" = "None" ]; then
    echo "ERROR: App Runner service '${SERVICE_NAME}' not found in region ${AWS_REGION}."
    echo "       Deploy it first: cd backend/researcher && uv run deploy.py"
    exit 1
fi

echo "Service ARN: ${SERVICE_ARN}"

# --- Resolve service URL ---
SERVICE_URL=$(aws apprunner describe-service \
    --profile "${AWS_PROFILE}" \
    --region "${AWS_REGION}" \
    --service-arn "${SERVICE_ARN}" \
    --query 'Service.ServiceUrl' \
    --output text)

if [ -z "${SERVICE_URL}" ] || [ "${SERVICE_URL}" = "None" ]; then
    echo "ERROR: Could not read ServiceUrl for ${SERVICE_ARN}"
    exit 1
fi

HEALTH_URL="https://${SERVICE_URL}/health"
echo "Health:  ${HEALTH_URL}"
echo ""

# --- Call /health ---
HTTP_CODE=$(curl -sS -o /tmp/alex_researcher_health.json -w "%{http_code}" "${HEALTH_URL}")
RESPONSE=$(cat /tmp/alex_researcher_health.json)

if [ "${HTTP_CODE}" = "200" ]; then
    echo "✓ HTTP ${HTTP_CODE}"
    if command -v jq >/dev/null 2>&1; then
        echo "${RESPONSE}" | jq '.'
    else
        echo "${RESPONSE}"
    fi
    rm -f /tmp/alex_researcher_health.json
    exit 0
else
    echo "✗ HTTP ${HTTP_CODE}"
    echo "${RESPONSE}"
    rm -f /tmp/alex_researcher_health.json
    exit 1
fi
