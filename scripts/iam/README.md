# IAM Setup Scripts

Automates **Guide 1: AWS Permissions Setup** for the Alex project.

## Prerequisites

- AWS CLI v2 installed and up to date
- AWS profiles configured:
  - `patrickcmd` — root/admin user (for creating policies and groups)
  - `aiengineer` — IAM user (for verification)

## Scripts

| Script | Guide Section | Profile | Description |
|--------|--------------|---------|-------------|
| `create_s3vectors_policy.sh` | 1.2 | `patrickcmd` | Creates the `AlexS3VectorsAccess` custom IAM policy |
| `create_alex_group.sh` | 1.3 & 1.4 | `patrickcmd` | Creates `AlexAccess` group, attaches policies, adds `aiengineer` user |
| `verify_permissions.sh` | 1.6 + Step 3 | `aiengineer` | Verifies permissions and outputs AWS Account ID |

## Usage

Run in order from the project root:

```bash
# Step 1: Create S3 Vectors custom policy
./scripts/iam/create_s3vectors_policy.sh

# Step 2: Create group, attach policies, add user
./scripts/iam/create_alex_group.sh

# Step 3: Verify permissions and get Account ID
./scripts/iam/verify_permissions.sh
```

All scripts are idempotent — safe to re-run without duplicating resources.

## Policies Attached to AlexAccess Group

- `AmazonSageMakerFullAccess` (AWS managed)
- `AmazonBedrockFullAccess` (AWS managed)
- `CloudWatchEventsFullAccess` (AWS managed)
- `AlexS3VectorsAccess` (custom — S3 Vectors full access)

> **Note:** Lambda, S3, CloudWatch, and API Gateway permissions are assumed to exist from other IAM groups.
