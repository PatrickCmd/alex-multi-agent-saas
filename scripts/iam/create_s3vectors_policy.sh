#!/usr/bin/env bash
set -euo pipefail

# Guide 1, Section 1.2: Create S3 Vectors Policy
# Creates the AlexS3VectorsAccess custom IAM policy

AWS_PROFILE="patrickcmd"
POLICY_NAME="AlexS3VectorsAccess"
POLICY_DESCRIPTION="Full access to S3 Vectors for Alex project"

echo "=== Creating S3 Vectors IAM Policy ==="
echo "Profile: ${AWS_PROFILE}"
echo "Policy:  ${POLICY_NAME}"
echo ""

# Check if policy already exists
EXISTING=$(aws iam list-policies \
    --profile "${AWS_PROFILE}" \
    --query "Policies[?PolicyName=='${POLICY_NAME}'].Arn" \
    --output text 2>/dev/null || true)

if [ -n "${EXISTING}" ] && [ "${EXISTING}" != "None" ]; then
    echo "Policy '${POLICY_NAME}' already exists: ${EXISTING}"
    echo "Skipping creation."
    exit 0
fi

# Create the policy document
POLICY_DOC=$(cat <<'EOF'
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Effect": "Allow",
            "Action": [
                "s3vectors:*"
            ],
            "Resource": "*"
        }
    ]
}
EOF
)

# Create the policy
POLICY_ARN=$(aws iam create-policy \
    --profile "${AWS_PROFILE}" \
    --policy-name "${POLICY_NAME}" \
    --description "${POLICY_DESCRIPTION}" \
    --policy-document "${POLICY_DOC}" \
    --query "Policy.Arn" \
    --output text)

echo "Policy created successfully!"
echo "ARN: ${POLICY_ARN}"
