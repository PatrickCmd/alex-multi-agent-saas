#!/usr/bin/env bash
set -euo pipefail

# Guide 2, Section 4: Test the SageMaker Embedding Endpoint
# Invokes the alex-embedding-endpoint with a sample payload and prints the
# resulting 384-dimension vector embedding.

AWS_PROFILE="aiengineer"
ENDPOINT_NAME="alex-embedding-endpoint"
AWS_REGION="${AWS_REGION:-$(aws configure get region --profile "${AWS_PROFILE}")}"
PAYLOAD_FILE="$(cd "$(dirname "$0")/../../backend" && pwd)/vectorize_me.json"
OUTPUT_FILE="$(mktemp -t sagemaker-output.XXXXXX.json)"

echo "=== Testing SageMaker Endpoint ==="
echo "Profile:  ${AWS_PROFILE}"
echo "Region:   ${AWS_REGION}"
echo "Endpoint: ${ENDPOINT_NAME}"
echo "Payload:  ${PAYLOAD_FILE}"
echo ""

# --- Step 1: Verify endpoint is InService ---
echo "--- Checking endpoint status ---"
STATUS=$(aws sagemaker describe-endpoint \
    --profile "${AWS_PROFILE}" \
    --region "${AWS_REGION}" \
    --endpoint-name "${ENDPOINT_NAME}" \
    --query "EndpointStatus" \
    --output text)

echo "Status: ${STATUS}"
if [ "${STATUS}" != "InService" ]; then
    echo "ERROR: Endpoint is not InService. Wait for deployment to complete."
    exit 1
fi
echo ""

# --- Step 2: Verify payload file exists ---
if [ ! -f "${PAYLOAD_FILE}" ]; then
    echo "ERROR: Payload file not found at ${PAYLOAD_FILE}"
    exit 1
fi

# --- Step 3: Invoke the endpoint ---
echo "--- Invoking endpoint (first call may take 10-60s for cold start) ---"
aws sagemaker-runtime invoke-endpoint \
    --profile "${AWS_PROFILE}" \
    --region "${AWS_REGION}" \
    --endpoint-name "${ENDPOINT_NAME}" \
    --content-type "application/json" \
    --body "fileb://${PAYLOAD_FILE}" \
    --output json \
    "${OUTPUT_FILE}" > /dev/null

echo "Invocation successful."
echo ""

# --- Step 4: Inspect the response ---
echo "--- Response summary ---"
if command -v jq >/dev/null 2>&1; then
    DIMS=$(jq '[.. | numbers] | length' "${OUTPUT_FILE}")
    FIRST5=$(jq -c '[.. | numbers] | .[0:5]' "${OUTPUT_FILE}")
    echo "Embedding dimensions: ${DIMS}"
    echo "First 5 values:       ${FIRST5}"
else
    echo "(install jq for pretty output — raw response below)"
    cat "${OUTPUT_FILE}"
    echo ""
fi

echo ""
echo "Full response saved to: ${OUTPUT_FILE}"
echo "=== Done ==="
