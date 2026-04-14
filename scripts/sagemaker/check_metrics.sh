c#!/usr/bin/env bash
set -euo pipefail

# Guide 2: Check CloudWatch metrics for the SageMaker embedding endpoint.
# Shows invocation counts, latency, and errors over a configurable time window.

AWS_PROFILE="aiengineer"
ENDPOINT_NAME="alex-embedding-endpoint"
VARIANT_NAME="AllTraffic"
AWS_REGION="${AWS_REGION:-$(aws configure get region --profile "${AWS_PROFILE}")}"

# Time window (default: last 1 hour). Override with: HOURS=24 ./check_metrics.sh
HOURS="${HOURS:-1}"
PERIOD="${PERIOD:-300}"  # 5-minute aggregation by default

# Portable UTC timestamps (works on macOS BSD date and GNU date)
END_TIME=$(date -u +%Y-%m-%dT%H:%M:%S)
if date -u -v-1H +%Y-%m-%dT%H:%M:%S >/dev/null 2>&1; then
    # BSD date (macOS)
    START_TIME=$(date -u -v-${HOURS}H +%Y-%m-%dT%H:%M:%S)
else
    # GNU date (Linux)
    START_TIME=$(date -u -d "${HOURS} hours ago" +%Y-%m-%dT%H:%M:%S)
fi

echo "=== SageMaker Endpoint Metrics ==="
echo "Profile:  ${AWS_PROFILE}"
echo "Region:   ${AWS_REGION}"
echo "Endpoint: ${ENDPOINT_NAME}"
echo "Window:   ${START_TIME} → ${END_TIME} (last ${HOURS}h, period ${PERIOD}s)"
echo ""

fetch_metric() {
    local METRIC_NAME="$1"
    local STATISTIC="$2"
    local DIMENSIONS="$3"

    aws cloudwatch get-metric-statistics \
        --profile "${AWS_PROFILE}" \
        --region "${AWS_REGION}" \
        --namespace "AWS/SageMaker" \
        --metric-name "${METRIC_NAME}" \
        --dimensions ${DIMENSIONS} \
        --start-time "${START_TIME}" \
        --end-time "${END_TIME}" \
        --period "${PERIOD}" \
        --statistics "${STATISTIC}" \
        --query "Datapoints | sort_by(@, &Timestamp)[].[Timestamp, ${STATISTIC}]" \
        --output table
}

ENDPOINT_DIMS="Name=EndpointName,Value=${ENDPOINT_NAME} Name=VariantName,Value=${VARIANT_NAME}"

echo "--- Invocations (Sum) ---"
fetch_metric "Invocations" "Sum" "${ENDPOINT_DIMS}"
echo ""

echo "--- Model Latency in microseconds (Average) ---"
fetch_metric "ModelLatency" "Average" "${ENDPOINT_DIMS}"
echo ""

echo "--- Overhead Latency in microseconds (Average) ---"
fetch_metric "OverheadLatency" "Average" "${ENDPOINT_DIMS}"
echo ""

echo "--- 4XX Errors (Sum) ---"
fetch_metric "Invocation4XXErrors" "Sum" "${ENDPOINT_DIMS}"
echo ""

echo "--- 5XX Errors (Sum) ---"
fetch_metric "Invocation5XXErrors" "Sum" "${ENDPOINT_DIMS}"
echo ""

echo "=== Done ==="
echo ""
echo "Tips:"
echo "  - Empty tables mean no data in that window (endpoint idle)."
echo "  - Run ./scripts/sagemaker/test_endpoint.sh first to generate traffic."
echo "  - Override window: HOURS=24 PERIOD=3600 ./scripts/sagemaker/check_metrics.sh"
