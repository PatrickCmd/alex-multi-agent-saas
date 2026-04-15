#!/usr/bin/env bash
set -euo pipefail

# Guide 3, Step 4: Retrieve the API Gateway API key value
# Fetches the API key ID from the `terraform/3_ingestion` outputs, then
# resolves it to the actual key value via API Gateway.

AWS_PROFILE="aiengineer"
AWS_REGION="${AWS_REGION:-$(aws configure get region --profile "${AWS_PROFILE}")}"
TERRAFORM_DIR="$(cd "$(dirname "$0")/../../terraform/3_ingestion" && pwd)"

echo "=== Get API Gateway API Key ==="
echo "Profile:   ${AWS_PROFILE}"
echo "Region:    ${AWS_REGION}"
echo "Terraform: ${TERRAFORM_DIR}"
echo ""

# --- Step 1: Resolve API key ID ---
if [ -n "${API_KEY_ID:-}" ]; then
    echo "Using API_KEY_ID from environment: ${API_KEY_ID}"
else
    echo "--- Reading API key ID from terraform output ---"
    if [ ! -d "${TERRAFORM_DIR}" ]; then
        echo "ERROR: Terraform directory not found at ${TERRAFORM_DIR}"
        exit 1
    fi

    pushd "${TERRAFORM_DIR}" >/dev/null

    # Try common output names (api_key_id, ingest_api_key_id)
    API_KEY_ID=$(terraform output -raw api_key_id 2>/dev/null \
        || terraform output -raw ingest_api_key_id 2>/dev/null \
        || true)

    popd >/dev/null

    if [ -z "${API_KEY_ID}" ]; then
        echo "ERROR: Could not read 'api_key_id' (or 'ingest_api_key_id') from terraform output."
        echo "       Run 'terraform output' in ${TERRAFORM_DIR} to see available outputs,"
        echo "       then re-run with: API_KEY_ID=<id> $0"
        exit 1
    fi

    echo "API key ID: ${API_KEY_ID}"
fi
echo ""

# --- Step 2: Fetch the API key value ---
echo "--- Fetching API key value ---"
API_KEY_VALUE=$(aws apigateway get-api-key \
    --profile "${AWS_PROFILE}" \
    --region "${AWS_REGION}" \
    --api-key "${API_KEY_ID}" \
    --include-value \
    --query 'value' \
    --output text)

if [ -z "${API_KEY_VALUE}" ] || [ "${API_KEY_VALUE}" = "None" ]; then
    echo "ERROR: Failed to retrieve API key value."
    exit 1
fi

echo "API key value retrieved successfully."
echo ""

# --- Step 3: Also fetch the ingest endpoint if available ---
ALEX_API_ENDPOINT=""
if [ -d "${TERRAFORM_DIR}" ]; then
    pushd "${TERRAFORM_DIR}" >/dev/null
    ALEX_API_ENDPOINT=$(terraform output -raw api_endpoint 2>/dev/null \
        || terraform output -raw ingest_api_endpoint 2>/dev/null \
        || true)
    popd >/dev/null
fi

# --- Step 4: Print .env-ready output ---
echo "=== Add to your .env ==="
echo "ALEX_API_KEY=${API_KEY_VALUE}"
if [ -n "${ALEX_API_ENDPOINT}" ]; then
    echo "ALEX_API_ENDPOINT=${ALEX_API_ENDPOINT}"
fi
echo ""
echo "=== Done ==="
