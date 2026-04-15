# S3 Vectors Scripts

Helper scripts for **Guide 3: Ingestion Pipeline** — automating creation of the S3 Vector bucket and index used for document storage.

## Prerequisites

- AWS CLI v2 (recent version — `s3vectors` is a separate namespace)
- AWS profile `aiengineer` configured with a default region
- `s3vectors:*` permissions on the `aiengineer` IAM user

## Scripts

| Script | Guide Section | Profile | Description |
|--------|---------------|---------|-------------|
| `create_vector_bucket.sh` | Step 1 | `aiengineer` | Creates `alex-vectors-<account-id>` bucket and `financial-research` index (384-dim, cosine). Idempotent. |
| `get_api_key.sh` | Step 4 | `aiengineer` | Reads the API key ID from `terraform/3_ingestion` outputs and resolves it to the actual API key value. Prints `.env`-ready lines. |
| `test_api_gateway.sh` | Step 6 (Optional) | `aiengineer` | Sends 5 synthetic financial research docs (AAPL, MSFT, JPM, LLY, XOM) through the API Gateway → Lambda → S3 Vectors pipeline. Reads `ALEX_API_ENDPOINT` and `ALEX_API_KEY` from `.env`. |

## Usage

Run from the project root:

```bash
./scripts/s3/create_vector_bucket.sh
```

The script auto-detects your AWS account ID and region, then creates:

- Vector bucket: `alex-vectors-<account-id>` (SSE-S3 encryption by default)
- Vector index: `financial-research` (dimension 384, distance metric cosine, data type float32)

Both operations are **idempotent** — re-running the script on an existing bucket/index is safe and will skip creation.

### Overriding Defaults

All values can be overridden via environment variables:

| Variable | Default | Description |
|----------|---------|-------------|
| `AWS_REGION` | profile default | AWS region to create resources in |
| `BUCKET_NAME` | `alex-vectors-<account-id>` | Vector bucket name |
| `INDEX_NAME` | `financial-research` | Vector index name |
| `DIMENSION` | `384` | Embedding vector dimension (matches `all-MiniLM-L6-v2`) |
| `DISTANCE_METRIC` | `cosine` | Similarity metric (`cosine` or `euclidean`) |
| `DATA_TYPE` | `float32` | Vector data type |

Examples:

```bash
# Use a different region
AWS_REGION=eu-west-1 ./scripts/s3/create_vector_bucket.sh

# Custom bucket/index names
BUCKET_NAME=my-vectors INDEX_NAME=my-index ./scripts/s3/create_vector_bucket.sh
```

## After Running

Add the bucket name to your `.env` file (printed at the end of the script):

```
VECTOR_BUCKET=alex-vectors-<account-id>
```

Then continue with Guide 3 Step 2 (package the Lambda) and Step 3 (`terraform apply` in `terraform/3_ingestion`).

## Notes

- S3 Vectors uses a **separate namespace** from regular S3 — you won't see these buckets in the standard S3 console view. Look under **"Vector buckets"** in the S3 console left navigation.
- Index `dimension` **must match** your embedding model. The SageMaker endpoint from Guide 2 uses `all-MiniLM-L6-v2` → 384 dimensions.
- The bucket is SSE-S3 encrypted by default. To use KMS, modify the script to pass `--encryption-configuration`.
