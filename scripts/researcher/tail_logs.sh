#!/usr/bin/env bash
set -euo pipefail

# Tail CloudWatch logs for the Alex researcher stack.
#
# Usage:
#   ./scripts/researcher/tail_logs.sh              # App Runner application logs (default)
#   ./scripts/researcher/tail_logs.sh app          # App Runner application logs
#   ./scripts/researcher/tail_logs.sh service      # App Runner service/build logs
#   ./scripts/researcher/tail_logs.sh scheduler    # Scheduler Lambda logs
#   ./scripts/researcher/tail_logs.sh list         # List all matching log groups
#
# Overrides via env:
#   AWS_PROFILE   (default: aiengineer)
#   AWS_REGION    (default: aws configure get region)
#   SINCE         (default: 5m) — how far back to start, e.g. 1h, 30m, 2d

AWS_PROFILE="${AWS_PROFILE:-aiengineer}"
AWS_REGION="${AWS_REGION:-$(aws configure get region --profile "${AWS_PROFILE}")}"
SINCE="${SINCE:-5m}"
TARGET="${1:-app}"

SERVICE_NAME="alex-researcher"
LAMBDA_NAME="alex-researcher-scheduler"

resolve_apprunner_log_group() {
    # $1 = suffix (application | service)
    local suffix="$1"
    aws logs describe-log-groups \
        --profile "${AWS_PROFILE}" \
        --region "${AWS_REGION}" \
        --log-group-name-prefix "/aws/apprunner/${SERVICE_NAME}" \
        --query "logGroups[?ends_with(logGroupName, '/${suffix}')].logGroupName | [0]" \
        --output text
}

tail_group() {
    local group="$1"
    if [ -z "${group}" ] || [ "${group}" = "None" ]; then
        echo "ERROR: Could not find log group. Has the service been deployed and received traffic?"
        exit 1
    fi
    echo "=== Tailing: ${group} (region=${AWS_REGION}, since=${SINCE}) ==="
    echo "    (Ctrl-C to stop)"
    echo ""
    exec aws logs tail "${group}" \
        --follow \
        --since "${SINCE}" \
        --profile "${AWS_PROFILE}" \
        --region "${AWS_REGION}"
}

case "${TARGET}" in
    app|application)
        LG=$(resolve_apprunner_log_group "application")
        tail_group "${LG}"
        ;;
    service|build)
        LG=$(resolve_apprunner_log_group "service")
        tail_group "${LG}"
        ;;
    scheduler|lambda)
        tail_group "/aws/lambda/${LAMBDA_NAME}"
        ;;
    list)
        echo "=== App Runner log groups (${SERVICE_NAME}) ==="
        aws logs describe-log-groups \
            --profile "${AWS_PROFILE}" \
            --region "${AWS_REGION}" \
            --log-group-name-prefix "/aws/apprunner/${SERVICE_NAME}" \
            --query 'logGroups[].logGroupName' \
            --output table
        echo ""
        echo "=== Scheduler Lambda log group ==="
        aws logs describe-log-groups \
            --profile "${AWS_PROFILE}" \
            --region "${AWS_REGION}" \
            --log-group-name-prefix "/aws/lambda/${LAMBDA_NAME}" \
            --query 'logGroups[].logGroupName' \
            --output table
        ;;
    *)
        echo "Unknown target: ${TARGET}"
        echo "Usage: $0 [app|service|scheduler|list]"
        exit 1
        ;;
esac
