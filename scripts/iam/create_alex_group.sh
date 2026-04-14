#!/usr/bin/env bash
set -euo pipefail

# Guide 1, Sections 1.3 & 1.4: Create AlexAccess Group and Add User
# Creates the AlexAccess IAM group, attaches required policies, and adds the aiengineer user

AWS_PROFILE="patrickcmd"
GROUP_NAME="AlexAccess"
IAM_USER="aiengineer"

# AWS managed policies to attach
MANAGED_POLICIES=(
    "arn:aws:iam::aws:policy/AmazonSageMakerFullAccess"
    "arn:aws:iam::aws:policy/AmazonBedrockFullAccess"
    "arn:aws:iam::aws:policy/CloudWatchEventsFullAccess"
)

# Custom policy created in section 1.2
CUSTOM_POLICY_NAME="AlexS3VectorsAccess"

echo "=== Creating AlexAccess IAM Group ==="
echo "Profile: ${AWS_PROFILE}"
echo "Group:   ${GROUP_NAME}"
echo "User:    ${IAM_USER}"
echo ""

# --- Step 1: Create the group ---
echo "--- Step 1: Creating group '${GROUP_NAME}' ---"

EXISTING_GROUP=$(aws iam get-group \
    --profile "${AWS_PROFILE}" \
    --group-name "${GROUP_NAME}" \
    --query "Group.GroupName" \
    --output text 2>/dev/null || true)

if [ "${EXISTING_GROUP}" = "${GROUP_NAME}" ]; then
    echo "Group '${GROUP_NAME}' already exists. Skipping creation."
else
    aws iam create-group \
        --profile "${AWS_PROFILE}" \
        --group-name "${GROUP_NAME}"
    echo "Group '${GROUP_NAME}' created."
fi
echo ""

# --- Step 2: Attach AWS managed policies ---
echo "--- Step 2: Attaching managed policies ---"

for POLICY_ARN in "${MANAGED_POLICIES[@]}"; do
    POLICY_SHORT=$(echo "${POLICY_ARN}" | awk -F'/' '{print $NF}')
    echo "  Attaching: ${POLICY_SHORT}"
    aws iam attach-group-policy \
        --profile "${AWS_PROFILE}" \
        --group-name "${GROUP_NAME}" \
        --policy-arn "${POLICY_ARN}"
done
echo "Managed policies attached."
echo ""

# --- Step 3: Attach custom S3 Vectors policy ---
echo "--- Step 3: Attaching custom policy '${CUSTOM_POLICY_NAME}' ---"

CUSTOM_POLICY_ARN=$(aws iam list-policies \
    --profile "${AWS_PROFILE}" \
    --query "Policies[?PolicyName=='${CUSTOM_POLICY_NAME}'].Arn" \
    --output text)

if [ -z "${CUSTOM_POLICY_ARN}" ] || [ "${CUSTOM_POLICY_ARN}" = "None" ]; then
    echo "ERROR: Custom policy '${CUSTOM_POLICY_NAME}' not found."
    echo "Please run create_s3vectors_policy.sh first."
    exit 1
fi

aws iam attach-group-policy \
    --profile "${AWS_PROFILE}" \
    --group-name "${GROUP_NAME}" \
    --policy-arn "${CUSTOM_POLICY_ARN}"
echo "Custom policy attached: ${CUSTOM_POLICY_ARN}"
echo ""

# --- Step 4: Add user to group ---
echo "--- Step 4: Adding user '${IAM_USER}' to group '${GROUP_NAME}' ---"

aws iam add-user-to-group \
    --profile "${AWS_PROFILE}" \
    --group-name "${GROUP_NAME}" \
    --user-name "${IAM_USER}"
echo "User '${IAM_USER}' added to group '${GROUP_NAME}'."
echo ""

# --- Verify ---
echo "=== Verification ==="
echo "Group policies:"
aws iam list-attached-group-policies \
    --profile "${AWS_PROFILE}" \
    --group-name "${GROUP_NAME}" \
    --query "AttachedPolicies[].PolicyName" \
    --output table

echo ""
echo "Group members:"
aws iam get-group \
    --profile "${AWS_PROFILE}" \
    --group-name "${GROUP_NAME}" \
    --query "Users[].UserName" \
    --output table

echo ""
echo "=== Done! ==="
