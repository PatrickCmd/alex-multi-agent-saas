#!/usr/bin/env bash
set -euo pipefail

# Guide 3, Step 1: Create S3 Vector Bucket and Index
# Creates the vector bucket `alex-vectors-<account-id>` and a `financial-research`
# index (384 dimensions, cosine distance) for the SageMaker embedding pipeline.

AWS_PROFILE="aiengineer"
AWS_REGION="${AWS_REGION:-$(aws configure get region --profile "${AWS_PROFILE}")}"

ACCOUNT_ID=$(aws sts get-caller-identity \
    --profile "${AWS_PROFILE}" \
    --region "${AWS_REGION}" \
    --query "Account" \
    --output text)

BUCKET_NAME="${BUCKET_NAME:-alex-vectors-${ACCOUNT_ID}}"
INDEX_NAME="${INDEX_NAME:-financial-research}"
DIMENSION="${DIMENSION:-384}"
DISTANCE_METRIC="${DISTANCE_METRIC:-cosine}"
DATA_TYPE="${DATA_TYPE:-float32}"

echo "=== Create S3 Vector Bucket + Index ==="
echo "Profile:   ${AWS_PROFILE}"
echo "Region:    ${AWS_REGION}"
echo "Account:   ${ACCOUNT_ID}"
echo "Bucket:    ${BUCKET_NAME}"
echo "Index:     ${INDEX_NAME} (dim=${DIMENSION}, metric=${DISTANCE_METRIC}, type=${DATA_TYPE})"
echo ""

# --- Step 1: Create the vector bucket (idempotent) ---
echo "--- Creating vector bucket ---"
if aws s3vectors get-vector-bucket \
    --profile "${AWS_PROFILE}" \
    --region "${AWS_REGION}" \
    --vector-bucket-name "${BUCKET_NAME}" >/dev/null 2>&1; then
    echo "Vector bucket '${BUCKET_NAME}' already exists — skipping creation."
else
    aws s3vectors create-vector-bucket \
        --profile "${AWS_PROFILE}" \
        --region "${AWS_REGION}" \
        --vector-bucket-name "${BUCKET_NAME}"
    echo "Vector bucket '${BUCKET_NAME}' created."
fi
echo ""

# --- Step 2: Create the vector index (idempotent) ---
echo "--- Creating vector index ---"
if aws s3vectors get-index \
    --profile "${AWS_PROFILE}" \
    --region "${AWS_REGION}" \
    --vector-bucket-name "${BUCKET_NAME}" \
    --index-name "${INDEX_NAME}" >/dev/null 2>&1; then
    echo "Index '${INDEX_NAME}' already exists — skipping creation."
else
    aws s3vectors create-index \
        --profile "${AWS_PROFILE}" \
        --region "${AWS_REGION}" \
        --vector-bucket-name "${BUCKET_NAME}" \
        --index-name "${INDEX_NAME}" \
        --data-type "${DATA_TYPE}" \
        --dimension "${DIMENSION}" \
        --distance-metric "${DISTANCE_METRIC}"
    echo "Index '${INDEX_NAME}' created."
fi
echo ""

# --- Step 3: Summary ---
echo "--- Summary ---"
aws s3vectors get-vector-bucket \
    --profile "${AWS_PROFILE}" \
    --region "${AWS_REGION}" \
    --vector-bucket-name "${BUCKET_NAME}" \
    --output table || true
echo ""
aws s3vectors get-index \
    --profile "${AWS_PROFILE}" \
    --region "${AWS_REGION}" \
    --vector-bucket-name "${BUCKET_NAME}" \
    --index-name "${INDEX_NAME}" \
    --output table || true

echo ""
echo "=== Done ==="
echo "Add this to your .env:"
echo "  VECTOR_BUCKET=${BUCKET_NAME}"
