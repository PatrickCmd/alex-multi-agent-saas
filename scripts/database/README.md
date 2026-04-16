# Database Scripts

Scripts for Guide 5: Database & Shared Infrastructure.

## Scripts

| Script | Purpose |
|--------|---------|
| `setup_iam_permissions.sh` | Creates IAM policy and attaches permissions needed for Aurora, Lambda, SQS, EventBridge, and Secrets Manager |

## setup_iam_permissions.sh

Automates Step 0 of Guide 5. Uses profile `patrickcmd` (root/admin) for policy creation and `aiengineer` for verification.

### What it does

1. Creates (or updates) the `AlexRDSCustomPolicy` with RDS, Data API, EC2 networking, Secrets Manager, and KMS permissions
2. Attaches it to the `AlexAccess` IAM group
3. Attaches 5 AWS managed policies: `AmazonRDSDataFullAccess`, `AWSLambda_FullAccess`, `AmazonSQSFullAccess`, `AmazonEventBridgeFullAccess`, `SecretsManagerReadWrite`
4. Lists all group policies for confirmation
5. Runs 7 verification checks with the `aiengineer` profile

### Usage

```bash
./scripts/database/setup_iam_permissions.sh
```

### Verification checks

| Check | Service | What it confirms |
|-------|---------|-----------------|
| `rds describe-db-clusters` | RDS | Can list Aurora clusters |
| `rds-data (CLI available)` | RDS Data API | CLI command is available |
| `secretsmanager list-secrets` | Secrets Manager | Can access secrets |
| `ec2 describe-vpcs` | EC2 | Can query VPC/networking |
| `lambda list-functions` | Lambda | Can list Lambda functions |
| `sqs list-queues` | SQS | Can list SQS queues |
| `events list-rules` | EventBridge | Can list EventBridge rules |

### Prerequisites

- AWS CLI configured with profiles `patrickcmd` and `aiengineer`
- `AlexAccess` IAM group already exists (created in Guide 1)
