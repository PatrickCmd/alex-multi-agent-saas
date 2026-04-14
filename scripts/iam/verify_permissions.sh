#!/usr/bin/env bash
set -euo pipefail

# Guide 1, Section 1.6 + Step 3: Verify Permissions and Get AWS Account ID

AWS_PROFILE="aiengineer"

echo "=== Verifying IAM Permissions ==="
echo "Profile: ${AWS_PROFILE}"
echo ""

# --- Verify identity ---
echo "--- Caller Identity ---"
aws sts get-caller-identity --profile "${AWS_PROFILE}"
echo ""

# --- Get Account ID ---
ACCOUNT_ID=$(aws sts get-caller-identity \
    --profile "${AWS_PROFILE}" \
    --query "Account" \
    --output text)
echo "AWS Account ID: ${ACCOUNT_ID}"
echo ""

# --- Verify SageMaker access ---
echo "--- SageMaker Access ---"
if aws sagemaker list-endpoints --profile "${AWS_PROFILE}" > /dev/null 2>&1; then
    echo "SageMaker: OK"
else
    echo "SageMaker: FAILED - check AlexAccess group policies"
fi

# --- Verify Bedrock access ---
echo "--- Bedrock Access ---"
if aws bedrock list-foundation-models --profile "${AWS_PROFILE}" --query "modelSummaries[0].modelId" --output text > /dev/null 2>&1; then
    echo "Bedrock: OK"
else
    echo "Bedrock: FAILED - check AlexAccess group policies"
fi

# --- Verify S3 Vectors access ---
echo "--- S3 Vectors Access ---"
if aws s3vectors list-vector-buckets --profile "${AWS_PROFILE}" > /dev/null 2>&1; then
    echo "S3 Vectors: OK"
else
    echo "S3 Vectors: FAILED - check AlexS3VectorsAccess policy"
fi

echo ""
echo "=== Done ==="
echo ""
echo "Your AWS Account ID for .env: ${ACCOUNT_ID}"
