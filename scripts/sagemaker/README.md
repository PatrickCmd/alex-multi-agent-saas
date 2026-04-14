# SageMaker Scripts

Helper scripts for **Guide 2: SageMaker Serverless Deployment** — testing the `alex-embedding-endpoint` and inspecting its CloudWatch metrics.

## Prerequisites

- SageMaker endpoint deployed via `terraform/2_sagemaker` (status must be `InService`)
- AWS CLI v2 installed
- AWS profile `aiengineer` configured with a default region
- `jq` (optional, for prettier output in `test_endpoint.sh`)

## Scripts

| Script | Guide Section | Profile | Description |
|--------|--------------|---------|-------------|
| `test_endpoint.sh` | Step 4 | `aiengineer` | Invokes the endpoint with `backend/vectorize_me.json` and shows embedding dimensions + sample values |
| `check_metrics.sh` | Try This: Check Model Metrics | `aiengineer` | Queries CloudWatch for Invocations, Latency, and Error metrics on the endpoint |

## Usage

Run from the project root:

```bash
# Test the endpoint (generates a 384-dim embedding)
./scripts/sagemaker/test_endpoint.sh

# Check CloudWatch metrics (last 1 hour by default)
./scripts/sagemaker/check_metrics.sh
```

### Overriding the Metrics Window

`check_metrics.sh` accepts two optional environment variables:

```bash
# Last 24 hours with 1-hour aggregation buckets
HOURS=24 PERIOD=3600 ./scripts/sagemaker/check_metrics.sh

# Last 15 minutes with 1-minute buckets
HOURS=1 PERIOD=60 ./scripts/sagemaker/check_metrics.sh
```

| Variable | Default | Description |
|----------|---------|-------------|
| `HOURS`  | `1`     | Lookback window in hours |
| `PERIOD` | `300`   | Aggregation period in seconds (min 60) |

### Overriding the Region

Both scripts auto-detect the AWS region from the `aiengineer` profile (`aws configure get region`). Override explicitly with:

```bash
AWS_REGION=eu-west-1 ./scripts/sagemaker/test_endpoint.sh
AWS_REGION=eu-west-1 ./scripts/sagemaker/check_metrics.sh
```

## Metrics Collected

`check_metrics.sh` pulls the following metrics from the `AWS/SageMaker` namespace, scoped to `EndpointName=alex-embedding-endpoint` and `VariantName=AllTraffic`:

- **Invocations** — total request count (Sum)
- **ModelLatency** — time spent inside the model container, in microseconds (Average)
- **OverheadLatency** — SageMaker infrastructure overhead, in microseconds (Average)
- **Invocation4XXErrors** — client-side errors (Sum)
- **Invocation5XXErrors** — server-side errors (Sum)

Empty tables mean there was no traffic in that window. Run `test_endpoint.sh` first to generate data.

## Typical Flow

```bash
# 1. Deploy the endpoint
cd terraform/2_sagemaker && terraform apply && cd ../..

# 2. Test it works
./scripts/sagemaker/test_endpoint.sh

# 3. Check metrics recorded
./scripts/sagemaker/check_metrics.sh
```

## Notes

- The first invocation can take **10-60 seconds** due to serverless cold start.
- CloudWatch metrics may take **1-3 minutes** to appear after an invocation.
- `test_endpoint.sh` saves the full raw response to a temp file and prints the path at the end.
