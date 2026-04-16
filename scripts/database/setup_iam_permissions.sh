#!/usr/bin/env bash
set -euo pipefail

# Guide 5, Step 0: Additional IAM Permissions for Aurora and related services
# Creates AlexRDSCustomPolicy, attaches it + managed policies to AlexAccess group,
# then verifies permissions with the aiengineer profile.

ADMIN_PROFILE="patrickcmd"
VERIFY_PROFILE="aiengineer"
GROUP_NAME="AlexAccess"
CUSTOM_POLICY_NAME="AlexRDSCustomPolicy"
CUSTOM_POLICY_DESCRIPTION="RDS and Data API permissions for Alex project"

# AWS managed policies required for Guide 5+
MANAGED_POLICIES=(
    "arn:aws:iam::aws:policy/AmazonRDSDataFullAccess"
    "arn:aws:iam::aws:policy/AWSLambda_FullAccess"
    "arn:aws:iam::aws:policy/AmazonSQSFullAccess"
    "arn:aws:iam::aws:policy/AmazonEventBridgeFullAccess"
    "arn:aws:iam::aws:policy/SecretsManagerReadWrite"
)

# Custom policy JSON (inline)
POLICY_DOCUMENT='{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "RDSPermissions",
      "Effect": "Allow",
      "Action": [
        "rds:CreateDBCluster",
        "rds:CreateDBInstance",
        "rds:CreateDBSubnetGroup",
        "rds:DeleteDBCluster",
        "rds:DeleteDBInstance",
        "rds:DeleteDBSubnetGroup",
        "rds:DescribeDBClusters",
        "rds:DescribeDBInstances",
        "rds:DescribeDBSubnetGroups",
        "rds:DescribeGlobalClusters",
        "rds:ModifyDBCluster",
        "rds:ModifyDBInstance",
        "rds:ModifyDBSubnetGroup",
        "rds:AddTagsToResource",
        "rds:ListTagsForResource",
        "rds:RemoveTagsFromResource",
        "rds-data:ExecuteStatement",
        "rds-data:BatchExecuteStatement",
        "rds-data:BeginTransaction",
        "rds-data:CommitTransaction",
        "rds-data:RollbackTransaction"
      ],
      "Resource": "*"
    },
    {
      "Sid": "EC2Permissions",
      "Effect": "Allow",
      "Action": [
        "ec2:DescribeVpcs",
        "ec2:DescribeVpcAttribute",
        "ec2:DescribeSubnets",
        "ec2:DescribeAvailabilityZones",
        "ec2:DescribeSecurityGroups",
        "ec2:CreateSecurityGroup",
        "ec2:DeleteSecurityGroup",
        "ec2:AuthorizeSecurityGroupIngress",
        "ec2:AuthorizeSecurityGroupEgress",
        "ec2:RevokeSecurityGroupIngress",
        "ec2:RevokeSecurityGroupEgress",
        "ec2:CreateTags",
        "ec2:DescribeTags"
      ],
      "Resource": "*"
    },
    {
      "Sid": "SecretsManagerPermissions",
      "Effect": "Allow",
      "Action": [
        "secretsmanager:CreateSecret",
        "secretsmanager:DeleteSecret",
        "secretsmanager:DescribeSecret",
        "secretsmanager:GetSecretValue",
        "secretsmanager:PutSecretValue",
        "secretsmanager:UpdateSecret"
      ],
      "Resource": "*"
    },
    {
      "Sid": "KMSPermissions",
      "Effect": "Allow",
      "Action": [
        "kms:CreateGrant",
        "kms:Decrypt",
        "kms:DescribeKey",
        "kms:Encrypt"
      ],
      "Resource": "*"
    }
  ]
}'

echo "=== Guide 5: Database IAM Permissions Setup ==="
echo "Admin profile:  ${ADMIN_PROFILE}"
echo "Verify profile: ${VERIFY_PROFILE}"
echo "Group:          ${GROUP_NAME}"
echo ""

# ─── Step 1: Create custom RDS policy ───────────────────────────────────────

echo "--- Step 1: Creating custom policy '${CUSTOM_POLICY_NAME}' ---"

EXISTING_POLICY_ARN=$(aws iam list-policies \
    --profile "${ADMIN_PROFILE}" \
    --query "Policies[?PolicyName=='${CUSTOM_POLICY_NAME}'].Arn" \
    --output text)

if [ -n "${EXISTING_POLICY_ARN}" ] && [ "${EXISTING_POLICY_ARN}" != "None" ]; then
    echo "Policy '${CUSTOM_POLICY_NAME}' already exists: ${EXISTING_POLICY_ARN}"
    echo "Updating policy with latest document..."

    # Create a new version and set as default
    aws iam create-policy-version \
        --profile "${ADMIN_PROFILE}" \
        --policy-arn "${EXISTING_POLICY_ARN}" \
        --policy-document "${POLICY_DOCUMENT}" \
        --set-as-default 2>/dev/null || echo "  (Policy document unchanged)"
    CUSTOM_POLICY_ARN="${EXISTING_POLICY_ARN}"
else
    CUSTOM_POLICY_ARN=$(aws iam create-policy \
        --profile "${ADMIN_PROFILE}" \
        --policy-name "${CUSTOM_POLICY_NAME}" \
        --description "${CUSTOM_POLICY_DESCRIPTION}" \
        --policy-document "${POLICY_DOCUMENT}" \
        --query "Policy.Arn" \
        --output text)
    echo "Created policy: ${CUSTOM_POLICY_ARN}"
fi
echo ""

# ─── Step 2: Attach custom policy to group ──────────────────────────────────

echo "--- Step 2: Attaching custom policy to '${GROUP_NAME}' ---"

aws iam attach-group-policy \
    --profile "${ADMIN_PROFILE}" \
    --group-name "${GROUP_NAME}" \
    --policy-arn "${CUSTOM_POLICY_ARN}"
echo "Attached: ${CUSTOM_POLICY_NAME}"
echo ""

# ─── Step 3: Attach managed policies ────────────────────────────────────────

echo "--- Step 3: Attaching managed policies to '${GROUP_NAME}' ---"

for POLICY_ARN in "${MANAGED_POLICIES[@]}"; do
    POLICY_SHORT=$(echo "${POLICY_ARN}" | awk -F'/' '{print $NF}')
    echo "  Attaching: ${POLICY_SHORT}"
    aws iam attach-group-policy \
        --profile "${ADMIN_PROFILE}" \
        --group-name "${GROUP_NAME}" \
        --policy-arn "${POLICY_ARN}"
done
echo "All managed policies attached."
echo ""

# ─── Step 4: Show all group policies ────────────────────────────────────────

echo "--- Step 4: Current group policies ---"
aws iam list-attached-group-policies \
    --profile "${ADMIN_PROFILE}" \
    --group-name "${GROUP_NAME}" \
    --query "AttachedPolicies[].PolicyName" \
    --output table
echo ""

# ─── Step 5: Verify permissions with aiengineer ─────────────────────────────

echo "--- Step 5: Verifying permissions (profile: ${VERIFY_PROFILE}) ---"
echo ""

PASS=0
FAIL=0

run_check() {
    local label="$1"
    shift
    echo -n "  ${label} ... "
    if "$@" > /dev/null 2>&1; then
        echo "OK"
        PASS=$((PASS + 1))
    else
        echo "FAILED"
        FAIL=$((FAIL + 1))
    fi
}

run_check "rds describe-db-clusters" \
    aws rds describe-db-clusters \
    --profile "${VERIFY_PROFILE}" \
    --query "DBClusters[].DBClusterIdentifier" \
    --output text

run_check "rds-data (CLI available)" \
    aws rds-data execute-statement help

run_check "secretsmanager list-secrets" \
    aws secretsmanager list-secrets \
    --profile "${VERIFY_PROFILE}" \
    --query "SecretList[].Name" \
    --output text

run_check "ec2 describe-vpcs" \
    aws ec2 describe-vpcs \
    --profile "${VERIFY_PROFILE}" \
    --query "Vpcs[].VpcId" \
    --output text

run_check "lambda list-functions" \
    aws lambda list-functions \
    --profile "${VERIFY_PROFILE}" \
    --query "Functions[].FunctionName" \
    --output text

run_check "sqs list-queues" \
    aws sqs list-queues \
    --profile "${VERIFY_PROFILE}" \
    --output text

run_check "events list-rules" \
    aws events list-rules \
    --profile "${VERIFY_PROFILE}" \
    --query "Rules[].Name" \
    --output text

echo ""
echo "=== Results: ${PASS} passed, ${FAIL} failed ==="

if [ "${FAIL}" -gt 0 ]; then
    echo ""
    echo "Some permission checks failed. Ensure the ${VERIFY_PROFILE} user"
    echo "is in the ${GROUP_NAME} group and policies have propagated."
    echo "(IAM changes can take a few seconds to propagate.)"
    exit 1
fi

echo ""
echo "All permissions verified. Ready for Guide 5: Database deployment."
