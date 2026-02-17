# Omni Deployment Guide

**Version:** 1.0
**Last Updated:** 2025-01-04

## Table of Contents

1. [Overview](#overview)
2. [Deployment Option 1: Docker Compose](#deployment-option-1-docker-compose-self-hosted)
3. [Deployment Option 2: AWS Terraform](#deployment-option-2-aws-terraform-managed)
4. [Environment Variables Reference](#environment-variables-reference)
5. [Resource Requirements](#resource-requirements)
6. [Security & Networking](#security--networking)
7. [Scaling Considerations](#scaling-considerations)
8. [Troubleshooting](#troubleshooting)

---

## Overview

Omni is an open-source enterprise search platform that provides unified search across multiple data sources with AI-powered semantic search. This guide covers two deployment strategies:

- **Docker Compose (Self-Hosted)**: Single-server deployment ideal for development, testing, or small-to-medium production environments
- **AWS Terraform (Managed)**: Multi-tier cloud deployment for enterprise production environments with high availability

### Architecture Components

**Core Services:**
- **Web**: SvelteKit frontend and API backend
- **Searcher**: Search query processing and ranking
- **Indexer**: Document processing and database writes
- **AI Service**: Embedding generation and LLM orchestration

**Connector Services:**
- Google Workspace (Drive, Docs, Gmail)
- Slack (messages, files)
- Atlassian (Confluence, Jira)

**Infrastructure:**
- PostgreSQL 17 (ParadeDB with full-text search + pgvector)
- Redis (caching and session management)
- Caddy (reverse proxy and load balancer)

---

## Deployment Option 1: Docker Compose (Self-Hosted)

### Prerequisites

- **Operating System**: Linux (Ubuntu 22.04+ recommended) or macOS
- **Docker**: 24.0+ with Docker Compose v2
- **Hardware**: See [Resource Requirements](#docker-compose-resource-requirements)
- **Network**: Internet access for pulling images and connecting to external APIs
- **Domain**: Optional (required for HTTPS and Google Workspace webhooks)

### Quick Start

1. **Download Omni**

   Download the Docker Compose deployment package from the [Omni releases page](https://github.com/getomnico/omni/releases):

   ```bash
   OMNI_VERSION="v0.5.0"
   curl -fsSL "https://github.com/getomnico/omni/releases/download/${OMNI_VERSION}/omni-docker-compose.tar.gz" \
     | tar xz
   cd omni
   ```

2. **Create Environment File**
   ```bash
   cp .env.example .env
   ```

3. **Configure Required Variables**

   Edit `.env` and set the following minimum required variables:

   ```bash
   # Database
   DATABASE_PASSWORD=<generate-secure-password>

   # Security
   SESSION_SECRET=<generate-32-char-secret>
   ENCRYPTION_KEY=<generate-32-char-key>
   ENCRYPTION_SALT=<generate-16-char-salt>

   # Application
   APP_URL=http://localhost:3000

   # LLM Provider (choose one)
   LLM_PROVIDER=anthropic  # or vllm, bedrock
   ANTHROPIC_API_KEY=<your-api-key>  # if using Anthropic

   # Embeddings
   EMBEDDING_PROVIDER=jina
   JINA_API_KEY=<your-jina-api-key>
   ```

4. **Start Services**

   **Development Mode:**
   ```bash
   docker compose -f docker/docker-compose.yml \
     -f docker/docker-compose.dev.yml \
     --env-file .env up -d
   ```

   **Production Mode (without vLLM):**
   ```bash
   docker compose -f docker/docker-compose.yml \
     -f docker/docker-compose.prod.yml \
     --env-file .env up -d
   ```

   **Production Mode (with vLLM):**
   ```bash
   docker compose -f docker/docker-compose.yml \
     -f docker/docker-compose.prod.yml \
     --env-file .env --profile vllm up -d
   ```

5. **Verify Deployment**
   ```bash
   # Check service health
   docker compose ps

   # View logs
   docker compose logs -f web
   ```

6. **Access Application**

   Open your browser to `http://localhost:3000` (or your configured APP_URL)

### Service Architecture

The Docker Compose deployment runs the following services:

```
┌─────────────────────────────────────────────────────────────┐
│                         Internet                             │
└───────────────────────────┬─────────────────────────────────┘
                            │
                    ┌───────▼────────┐
                    │  Caddy (80/443)│
                    │  Load Balancer │
                    └───────┬────────┘
                            │
                    ┌───────▼────────┐
                    │   Web (3000)   │
                    │   SvelteKit    │
                    └───┬────────┬───┘
                        │        │
        ┌───────────────┼────────┼──────────────┐
        │               │        │              │
┌───────▼────────┐ ┌───▼───┐ ┌─▼──────┐ ┌─────▼──────┐
│ Searcher (3001)│ │Indexer│ │AI (3003)│ │ Connectors │
│                │ │ (3002)│ │         │ │ (4001-4003)│
└────┬───────┬───┘ └───┬───┘ └─┬──────┘ └─────┬──────┘
     │       │         │       │              │
     │   ┌───▼─────────▼───────▼──────────────▼───┐
     │   │        PostgreSQL (5432)                │
     │   │          ParadeDB                       │
     │   └─────────────────────────────────────────┘
     │
     └───────────────────────┐
                     ┌───────▼──────┐
                     │ Redis (6379) │
                     └──────────────┘
```

### Docker Compose Files

- **docker-compose.yml**: Base configuration (production-ready)
- **docker-compose.dev.yml**: Development overrides (exposed ports, hot-reload)
- **docker-compose.prod.yml**: Production overrides (uses pre-built images from GHCR)

### Volumes

The following persistent volumes are created:

- `postgres_data`: PostgreSQL database files
- `redis_data`: Redis persistence (AOF)
- `ai_models`: AI model cache
- `vllm_models`: vLLM HuggingFace model cache
- `caddy_data`: Caddy TLS certificates
- `caddy_config`: Caddy configuration

### Health Checks

All services include health checks:

- **PostgreSQL**: `pg_isready` (10s interval)
- **Redis**: `redis-cli ping` (10s interval)
- **vLLM**: HTTP GET `/health` (30s interval)
- **Application Services**: HTTP GET `/health` endpoints

### Upgrading

To upgrade to a new version:

```bash
# Pull latest images
docker compose -f docker/docker-compose.yml \
  -f docker/docker-compose.prod.yml pull

# Restart services
docker compose -f docker/docker-compose.yml \
  -f docker/docker-compose.prod.yml \
  --env-file .env up -d
```

Database migrations run automatically via the `migrator` container on startup.

### Backup & Recovery

**Database Backup:**
```bash
# Backup
docker compose exec postgres pg_dump -U omni omni > backup.sql

# Restore
docker compose exec -T postgres psql -U omni omni < backup.sql
```

**Volume Backup:**
```bash
# Backup all volumes
docker run --rm \
  -v omni_postgres_data:/data \
  -v $(pwd):/backup \
  ubuntu tar czf /backup/postgres_backup.tar.gz /data
```

---

## Deployment Option 2: AWS Terraform (Managed)

### Architecture Overview

The AWS deployment uses a multi-tier architecture with ECS Fargate, RDS/ParadeDB, and ElastiCache:

```
┌──────────────────────────────────────────────────────────────┐
│                         Internet                              │
└────────────────────────────┬─────────────────────────────────┘
                             │
                    ┌────────▼────────┐
                    │  Route 53 DNS   │
                    └────────┬────────┘
                             │
┌────────────────────────────▼─────────────────────────────────┐
│                    Application Load Balancer                  │
│                  (Public Subnets - Multi-AZ)                  │
└────────────────────────────┬─────────────────────────────────┘
                             │
┌────────────────────────────▼─────────────────────────────────┐
│                  Private Subnets (Multi-AZ)                   │
│  ┌──────────────────────────────────────────────────────┐   │
│  │              ECS Fargate Cluster                      │   │
│  │  ┌─────┐  ┌────────┐  ┌───────┐  ┌────┐  ┌────────┐ │   │
│  │  │ Web │  │Searcher│  │Indexer│  │ AI │  │Connectors│ │   │
│  │  └──┬──┘  └───┬────┘  └───┬───┘  └─┬──┘  └───┬────┘ │   │
│  └─────┼─────────┼───────────┼────────┼─────────┼──────┘   │
│        │         │           │        │         │           │
│    ┌───▼─────────▼───────────▼────────▼─────────▼──┐       │
│    │         RDS PostgreSQL or ParadeDB on ECS       │       │
│    │              (Multi-AZ Optional)                │       │
│    └─────────────────────────────────────────────────┘       │
│                                                               │
│    ┌─────────────────────────────────────────────────┐       │
│    │          ElastiCache Redis Cluster              │       │
│    └─────────────────────────────────────────────────┘       │
└───────────────────────────────────────────────────────────────┘
         │                                        │
         │                                        │
┌────────▼────────┐                      ┌────────▼────────┐
│  AWS Secrets    │                      │   CloudWatch    │
│    Manager      │                      │      Logs       │
└─────────────────┘                      └─────────────────┘
         │                                        │
         │                                        │
┌────────▼────────┐                      ┌────────▼────────┐
│   S3 Buckets    │                      │  AWS Bedrock    │
│  (Content +     │                      │   (Optional)    │
│   Batch)        │                      └─────────────────┘
└─────────────────┘
```

### Prerequisites

- **AWS Account**: With administrative access
- **Terraform**: Version 1.0 or higher
- **AWS CLI**: Configured with credentials (`aws configure`)
- **Domain**: For HTTPS (optional but recommended)
- **ACM Certificate**: SSL/TLS certificate in AWS Certificate Manager (for HTTPS)

### Deployment Steps

#### 1. Download Terraform Configuration

Download the AWS Terraform configuration from the [Omni releases page](https://github.com/getomnico/omni/releases):

```bash
OMNI_VERSION="v0.5.0"
curl -fsSL "https://github.com/getomnico/omni/releases/download/${OMNI_VERSION}/omni-terraform-aws.tar.gz" \
  | tar xz
cd terraform-aws
```

#### 2. Configure Backend (Optional)

For team deployments, configure S3 backend for Terraform state:

```bash
cp backend.tf.example backend.tf
```

Edit `backend.tf`:
```hcl
terraform {
  backend "s3" {
    bucket = "your-terraform-state-bucket"
    key    = "omni/terraform.tfstate"
    region = "us-east-1"
    encrypt = true
  }
}
```

#### 3. Configure Variables

Copy the example variables file:

```bash
cp terraform.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars`:

```hcl
# Required Variables
customer_name = "acme-corp"  # Lowercase, hyphens only
github_org    = "omnihq"     # GitHub org for container images
jina_api_key  = "jina_xxxxxxxxxxxxx"

# Infrastructure
region      = "us-east-1"
environment = "production"

# Database Configuration
use_rds              = false  # true = RDS, false = ParadeDB on ECS
database_name        = "omni"
database_username    = "omni"

# For RDS (when use_rds = true)
db_instance_class           = "db.t3.micro"  # or db.r5.large for production
db_allocated_storage        = 20
db_backup_retention_period  = 7
db_multi_az                 = false  # true for HA

# For ParadeDB (when use_rds = false)
paradedb_instance_type = "t3.small"  # or r5.large for production
paradedb_volume_size   = 50

# Cache
redis_node_type = "cache.t3.micro"  # or cache.r5.large for production

# ECS
ecs_task_cpu       = "512"   # 512 = 0.5 vCPU, 1024 = 1 vCPU
ecs_task_memory    = "1024"  # 1024 = 1 GB
ecs_desired_count  = 1       # 2-3 for production

# Load Balancer & Domain
custom_domain       = "omni.yourcompany.com"
ssl_certificate_arn = "arn:aws:acm:us-east-1:xxxxx:certificate/xxxxx"

# Application
google_client_id     = "your-google-oauth-client-id"
google_client_secret = "your-google-oauth-secret"
resend_api_key      = "re_xxxxxxxxxxxxx"
```

#### 4. Initialize Terraform

```bash
terraform init
```

#### 5. Plan Deployment

```bash
terraform plan -out=tfplan
```

Review the planned changes carefully.

#### 6. Apply Deployment

```bash
terraform apply tfplan
```

This will take approximately **15-20 minutes** to complete.

#### 7. Configure DNS

After deployment, Terraform outputs the ALB DNS name:

```bash
terraform output alb_dns_name
```

Create a CNAME record in your DNS provider:
```
omni.<your domain>.com  CNAME  omni-acme-corp-alb-xxxxx.us-east-1.elb.amazonaws.com
```

#### 8. Verify Deployment

```bash
# Get the application URL
terraform output omni_url

# Check ECS services
aws ecs list-services --cluster $(terraform output -raw ecs_cluster_name)

# View logs
aws logs tail $(terraform output -raw log_group_name) --follow
```

### Terraform Modules

The deployment is organized into the following modules:

#### `networking`
Creates VPC, subnets, NAT gateway, security groups:
- VPC: 10.0.0.0/16
- 2 Public Subnets (10.0.1.0/24, 10.0.2.0/24)
- 2 Private Subnets (10.0.11.0/24, 10.0.12.0/24)
- Internet Gateway, NAT Gateway
- Security groups for ALB, ECS, Database, Redis

#### `secrets`
Manages AWS Secrets Manager:
- Database password (auto-generated)
- Encryption key (auto-generated)
- Encryption salt (auto-generated)
- Session secret (auto-generated)
- Jina API key (from variable)

#### `database`
Provisions database (RDS or ParadeDB):
- **RDS**: PostgreSQL 17.4, encrypted, automated backups
- **ParadeDB**: ECS Fargate task with persistent EBS volume

#### `cache`
Creates ElastiCache Redis cluster:
- Redis 7.1 in private subnets
- Encryption in transit and at rest

#### `load_balancer`
Sets up Application Load Balancer:
- Internet-facing ALB
- HTTP (redirects to HTTPS) and HTTPS listeners
- Target group for web service
- Health checks on `/health`

#### `storage`
Creates S3 buckets:
- Content storage bucket (encrypted)
- Batch inference bucket (7-day lifecycle)
- IAM role for Bedrock batch jobs

#### `compute`
Deploys ECS cluster and services:
- 5 ECS services (web, searcher, indexer, ai, google-connector)
- Fargate launch type
- Service Discovery (AWS Cloud Map)
- Task execution and task IAM roles
- CloudWatch Logs integration

#### `migrations`
Handles database migrations:
- Lambda function to trigger migration task
- Runs migrations automatically on `terraform apply`

#### `monitoring`
Sets up CloudWatch:
- Log group with 30-day retention
- Container Insights on ECS cluster

### Database Options

#### Option 1: Amazon RDS PostgreSQL

**Pros:**
- Fully managed (automated backups, patching)
- Multi-AZ high availability
- Read replicas for scaling
- Performance Insights

**Cons:**
- Requires ParadeDB extensions to be installed separately
- May not support all ParadeDB features
- Higher cost

**Configuration:**
```hcl
use_rds                    = true
db_instance_class          = "db.r5.large"
db_allocated_storage       = 100
db_backup_retention_period = 30
db_multi_az                = true
```

#### Option 2: ParadeDB on ECS Fargate

**Pros:**
- Full ParadeDB feature set
- PostgreSQL 17 with optimized full-text search
- pgvector extension included
- Lower cost

**Cons:**
- Self-managed (requires monitoring)
- Manual failover setup for HA
- Backup strategy needed

**Configuration:**
```hcl
use_rds                = false
paradedb_instance_type = "r5.large"
paradedb_volume_size   = 200
```

### Cost Estimation

#### Development/Staging (~$150-250/month)

```
ECS Fargate (5 services × 0.5 vCPU × 1 GB)  $50
NAT Gateway (1)                              $35
Application Load Balancer                    $20
RDS db.t3.micro OR ParadeDB on t3.small      $30
ElastiCache cache.t3.micro                   $15
S3 Storage (minimal)                         $5
Data Transfer                                $20
Secrets Manager                              $5
CloudWatch Logs                              $10
───────────────────────────────────────────────
Total (estimated)                         ~$190/month
```

#### Production (~$800-2000/month)

```
ECS Fargate (5 services × 3 tasks × 1 vCPU × 2 GB)  $300-400
NAT Gateway (2, multi-AZ)                            $70
Application Load Balancer                            $40
RDS db.r5.large (Multi-AZ) OR ParadeDB r5.large      $350-450
ElastiCache cache.r5.large                           $150
S3 Storage (100 GB + requests)                       $50
Data Transfer                                        $100
Secrets Manager                                      $10
CloudWatch Logs                                      $30
AWS Bedrock (if used)                                Variable
───────────────────────────────────────────────────
Total (estimated)                               ~$1100-1300/month
```

Costs vary based on usage, data volume, and AWS region. Use the [AWS Pricing Calculator](https://calculator.aws/) for precise estimates.

### Updating the Deployment

To update infrastructure or application versions:

```bash
# Update Terraform configuration
vim terraform.tfvars

# Plan changes
terraform plan -out=tfplan

# Apply changes
terraform apply tfplan
```

ECS services automatically pull new container images during deployment.

### Destroying the Deployment

**WARNING**: This will permanently delete all resources and data.

```bash
terraform destroy
```

---

## Environment Variables Reference

### Database Configuration

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `DATABASE_HOST` | Yes | `postgres` | Database hostname |
| `DATABASE_PORT` | Yes | `5432` | Database port |
| `DATABASE_USERNAME` | Yes | `omni` | Database username |
| `DATABASE_PASSWORD` | Yes | - | Database password (use strong password) |
| `DATABASE_NAME` | Yes | `omni` | Database name |
| `DATABASE_SSL` | No | `false` | Enable SSL for database connection |
| `DB_MAX_CONNECTIONS` | No | `10` | Connection pool size per service |
| `DB_ACQUIRE_TIMEOUT_SECONDS` | No | `3` | Connection acquisition timeout |

### Redis Configuration

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `REDIS_URL` | Yes | `redis://redis:6379` | Redis connection URL |

### Application Configuration

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `APP_URL` | Yes | `http://localhost:3000` | Public-facing application URL |
| `OMNI_DOMAIN` | No | `localhost` | Domain name for the application |
| `SESSION_SECRET` | Yes | - | Secret key for session encryption (32+ chars) |
| `SESSION_COOKIE_NAME` | No | `auth-session` | Name of the session cookie |
| `SESSION_DURATION_DAYS` | No | `7` | Session expiry in days |

### Encryption Configuration

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `ENCRYPTION_KEY` | Yes | - | Encryption key for OAuth tokens (32+ chars) |
| `ENCRYPTION_SALT` | Yes | - | Salt for key derivation (16+ chars) |

### Service Ports

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `WEB_PORT` | No | `3000` | SvelteKit web application port |
| `SEARCHER_PORT` | No | `3001` | Search service port |
| `INDEXER_PORT` | No | `3002` | Indexer service port |
| `AI_SERVICE_PORT` | No | `3003` | AI service port |
| `GOOGLE_CONNECTOR_PORT` | No | `4001` | Google connector port |
| `SLACK_CONNECTOR_PORT` | No | `4002` | Slack connector port |
| `ATLASSIAN_CONNECTOR_PORT` | No | `4003` | Atlassian connector port |
| `VLLM_PORT` | No | `8000` | vLLM inference server port |

### Inter-Service URLs

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `SEARCHER_URL` | Yes | `http://searcher:3001` | Search service URL |
| `INDEXER_URL` | Yes | `http://indexer:3002` | Indexer service URL |
| `AI_SERVICE_URL` | Yes | `http://ai:3003` | AI service URL |
| `GOOGLE_CONNECTOR_URL` | Yes | `http://google-connector:4001` | Google connector URL |

### Feature Flags

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `AI_ANSWER_ENABLED` | No | `true` | Enable AI-generated answers in search results |
| `AI_FIRST_SEARCH_ENABLED` | No | `true` | Display AI answers before search results |

### Google Workspace Connector

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `GOOGLE_CLIENT_ID` | Yes | - | Google OAuth 2.0 client ID |
| `GOOGLE_CLIENT_SECRET` | Yes | - | Google OAuth 2.0 client secret |
| `GOOGLE_REDIRECT_URI` | Yes | - | OAuth callback URL (e.g., `http://localhost:3000/api/oauth/google/callback`) |
| `GOOGLE_SYNC_INTERVAL_SECONDS` | No | `86400` | Interval between full syncs (24 hours) |
| `GOOGLE_MAX_AGE_DAYS` | No | `730` | Maximum age of files to index (2 years) |
| `GOOGLE_WEBHOOK_URL` | No | - | HTTPS URL for receiving real-time updates (requires valid SSL) |
| `WEBHOOK_RENEWAL_CHECK_INTERVAL_SECONDS` | No | `3600` | Interval to check and renew webhooks (1 hour) |

### Slack Connector

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `SLACK_CLIENT_ID` | Yes | - | Slack OAuth client ID |
| `SLACK_CLIENT_SECRET` | Yes | - | Slack OAuth client secret |
| `SLACK_BOT_TOKEN` | Yes | - | Slack bot token (starts with `xoxb-`) |

### Atlassian Connector

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `ATLASSIAN_CLIENT_ID` | Yes | - | Atlassian OAuth client ID |
| `ATLASSIAN_CLIENT_SECRET` | Yes | - | Atlassian OAuth client secret |
| `ATLASSIAN_BASE_URL` | Yes | - | Atlassian instance URL (e.g., `https://<your domain>.atlassian.net`) |
| `ATLASSIAN_USER_EMAIL` | Yes | - | User email for API authentication |
| `ATLASSIAN_API_TOKEN` | Yes | - | Atlassian API token |

### AI Service Configuration

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `MODEL_PATH` | No | `/models` | Directory for model storage |
| `EMBEDDING_MODEL` | No | `intfloat/e5-large-v2` | HuggingFace embedding model |
| `EMBEDDING_DIMENSIONS` | No | `1024` | Dimension of embedding vectors |
| `EMBEDDING_PROVIDER` | Yes | `jina` | Embedding provider (`jina` or `local` or `bedrock`) |
| `JINA_API_KEY` | Conditional | - | Jina AI API key (required if `EMBEDDING_PROVIDER=jina`) |
| `AI_WORKERS` | No | `1` | Number of uvicorn worker processes |
| `CUDA_VISIBLE_DEVICES` | No | `0` | GPU device ID for local models |

### LLM Provider Configuration

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `LLM_PROVIDER` | Yes | `vllm` | LLM provider: `vllm`, `anthropic`, or `bedrock` |

**For vLLM Provider:**

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `VLLM_URL` | Yes | `http://vllm:8000` | vLLM service URL |
| `VLLM_MODEL` | No | `microsoft/Phi-3-mini-4k-instruct` | HuggingFace model to load |
| `VLLM_DTYPE` | No | `auto` | Data type: `auto`, `float16`, `bfloat16` |
| `VLLM_API_KEY` | No | `token-abc123` | API key for vLLM authentication |
| `VLLM_MAX_MODEL_LEN` | No | `2048` | Maximum context length |

**For Anthropic Provider:**

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `ANTHROPIC_API_KEY` | Yes | - | Anthropic API key |
| `ANTHROPIC_MODEL` | No | `claude-sonnet-4-20250514` | Claude model version |
| `ANTHROPIC_MAX_TOKENS` | No | `4096` | Maximum tokens in response |

**For AWS Bedrock Provider:**

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `BEDROCK_MODEL_ID` | No | `us.anthropic.claude-sonnet-4-20250514-v1:0` | Bedrock model ID |
| `TITLE_GENERATION_MODEL_ID` | No | `us.anthropic.claude-haiku-4-5-20251001-v1:0` | Model for title generation |
| `AWS_REGION` | Yes | - | AWS region for Bedrock |
| `AWS_ACCESS_KEY_ID` | Conditional | - | AWS access key (if not using IAM role) |
| `AWS_SECRET_ACCESS_KEY` | Conditional | - | AWS secret key (if not using IAM role) |

### Batch Embedding Inference (AWS Bedrock)

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `ENABLE_EMBEDDING_BATCH_INFERENCE` | No | `false` | Enable batch processing for embeddings |
| `EMBEDDING_BATCH_S3_BUCKET` | Conditional | - | S3 bucket for batch files (required if batch enabled) |
| `EMBEDDING_BATCH_BEDROCK_ROLE_ARN` | Conditional | - | IAM role ARN for Bedrock (required if batch enabled) |
| `EMBEDDING_BATCH_MIN_DOCUMENTS` | No | `100` | Minimum documents to trigger batch job |
| `EMBEDDING_BATCH_MAX_DOCUMENTS` | No | `50000` | Maximum documents per batch |
| `EMBEDDING_BATCH_ACCUMULATION_TIMEOUT_SECONDS` | No | `300` | Wait time before starting batch (5 min) |
| `EMBEDDING_BATCH_ACCUMULATION_POLL_INTERVAL` | No | `10` | Interval to check queue (10 sec) |
| `EMBEDDING_BATCH_MONITOR_POLL_INTERVAL` | No | `300` | Interval to check batch status (5 min) |

### Storage Configuration

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `STORAGE_BACKEND` | Yes | `s3` | Storage backend: `s3` or `local` |
| `S3_BUCKET` | Conditional | - | S3 bucket name (required if `STORAGE_BACKEND=s3`) |
| `S3_REGION` | Conditional | - | S3 region (required if `STORAGE_BACKEND=s3`) |
| `AWS_ACCESS_KEY_ID` | Conditional | - | AWS access key (if not using IAM role) |
| `AWS_SECRET_ACCESS_KEY` | Conditional | - | AWS secret key (if not using IAM role) |
| `AWS_SESSION_TOKEN` | No | - | AWS session token (for temporary credentials) |

### Email Configuration

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `EMAIL_PROVIDER` | Yes | `resend` | Email provider: `resend` or `smtp` |
| `EMAIL_FROM` | Yes | `Omni <noreply@yourdomain.com>` | From email address |

**For Resend Provider:**

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `RESEND_API_KEY` | Yes | - | Resend API key |

**For SMTP Provider:**

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `EMAIL_HOST` | Yes | - | SMTP server hostname |
| `EMAIL_PORT` | Yes | `587` | SMTP server port |
| `EMAIL_USER` | Yes | - | SMTP username |
| `EMAIL_PASSWORD` | Yes | - | SMTP password |
| `EMAIL_SECURE` | No | `true` | Use TLS/SSL |

### Logging & Monitoring

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `RUST_LOG` | No | `info` | Rust log level: `trace`, `debug`, `info`, `warn`, `error` |
| `LOG_LEVEL` | No | `debug` | Python log level: `DEBUG`, `INFO`, `WARNING`, `ERROR` |

### Telemetry (OpenTelemetry)

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `OTEL_EXPORTER_OTLP_ENDPOINT` | No | - | OTLP collector endpoint (empty = disabled) |
| `OTEL_DEPLOYMENT_ID` | No | - | Deployment identifier for tracing |
| `OTEL_DEPLOYMENT_ENVIRONMENT` | No | `development` | Environment name: `development`, `staging`, `production` |
| `SERVICE_VERSION` | No | `0.1.0` | Service version for tracing |

### HTTPS & SSL (Production)

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `ACME_EMAIL` | Conditional | - | Email for Let's Encrypt (required for HTTPS) |
| `CLIO_DOMAIN` | Conditional | - | Domain name for Caddy (required for HTTPS) |

### Search Configuration

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `TYPO_TOLERANCE_ENABLED` | No | `true` | Enable typo tolerance in search |
| `TYPO_TOLERANCE_MAX_DISTANCE` | No | `2` | Maximum Levenshtein distance for typo correction |
| `TYPO_TOLERANCE_MIN_WORD_LENGTH` | No | `4` | Minimum word length to apply typo correction |

---

## Resource Requirements

### Docker Compose Resource Requirements

#### Minimum (Development/Testing)

| Component | CPU | RAM | Disk | Notes |
|-----------|-----|-----|------|-------|
| **Total Host** | 4 cores | 8 GB | 50 GB | Minimum viable configuration |
| PostgreSQL | 1 core | 2 GB | 20 GB | Shared memory: 4 GB |
| Redis | 0.5 core | 512 MB | 5 GB | AOF persistence enabled |
| Web | 0.5 core | 512 MB | 1 GB | SvelteKit SSR |
| Searcher | 0.5 core | 1 GB | 1 GB | Rust service |
| Indexer | 0.5 core | 1 GB | 1 GB | Rust service |
| AI Service | 0.5 core | 2 GB | 10 GB | Without GPU, using API providers |
| Connectors | 0.5 core | 1 GB | 1 GB | All connectors combined |
| Caddy | 0.25 core | 256 MB | 1 GB | Reverse proxy |

#### Recommended (Production)

| Component | CPU | RAM | Disk | Notes |
|-----------|-----|-----|------|-------|
| **Total Host** | 16 cores | 32 GB | 200 GB SSD | Production workload |
| PostgreSQL | 4 cores | 8 GB | 100+ GB | SSD strongly recommended |
| Redis | 2 cores | 4 GB | 10 GB | For large session/cache data |
| Web | 2 cores | 4 GB | 5 GB | Multiple concurrent users |
| Searcher | 2 cores | 4 GB | 5 GB | Search query processing |
| Indexer | 2 cores | 4 GB | 5 GB | Document processing |
| AI Service | 2 cores | 8 GB | 50 GB | Model storage |
| vLLM (optional) | 4 cores | 12+ GB GPU VRAM | 50 GB | NVIDIA GPU required |
| Connectors | 1 core | 2 GB | 5 GB | Per connector |
| Caddy | 1 core | 1 GB | 5 GB | SSL termination |

#### GPU Requirements (for vLLM)

If running vLLM locally for LLM inference:

- **GPU**: NVIDIA GPU with CUDA support
- **VRAM**: 12+ GB (16 GB recommended)
- **Models**:
  - Phi-3-mini-4k (4 GB VRAM)
  - Mistral-7B (14 GB VRAM)
  - Llama 3.1 8B (16 GB VRAM)

**Recommended GPUs**: NVIDIA RTX 3090, RTX 4090, A4000, A5000, or higher

#### Storage Breakdown

- **PostgreSQL**: Grows with document count (~1-5 MB per document including metadata + embeddings)
- **Redis**: Session data + search cache (~1-5 GB typical)
- **AI Models**: 5-50 GB depending on embedding and LLM models
- **Caddy Certificates**: < 100 MB

#### Network Requirements

- **Bandwidth**: 100+ Mbps for document synchronization
- **Latency**: < 50ms to external APIs (Google, Slack, etc.)
- **Ports**:
  - 80 (HTTP)
  - 443 (HTTPS)
  - Outbound HTTPS (443) for API access

### AWS Terraform Resource Requirements

#### Development/Staging Configuration

| Component | Instance Type | vCPU | RAM | Storage | Quantity |
|-----------|---------------|------|-----|---------|----------|
| **ECS Tasks** | Fargate | 0.5 | 1 GB | - | 5 services × 1 task |
| **Database** | db.t3.micro OR t3.small ECS | 2 | 1-2 GB | 20-50 GB | 1 |
| **Cache** | cache.t3.micro | 2 | 0.5 GB | - | 1 node |
| **NAT Gateway** | - | - | - | - | 1 |
| **Load Balancer** | ALB | - | - | - | 1 |

**Total Estimated Cost**: $150-250/month

#### Production Configuration

| Component | Instance Type | vCPU | RAM | Storage | Quantity |
|-----------|---------------|------|-----|---------|----------|
| **ECS Tasks** | Fargate | 1-2 | 2-4 GB | - | 5 services × 2-3 tasks |
| **Database** | db.r5.large OR r5.large ECS | 2 | 16 GB | 100-500 GB | 1-2 (Multi-AZ) |
| **Cache** | cache.r5.large | 2 | 13.5 GB | - | 2+ nodes (cluster) |
| **NAT Gateway** | - | - | - | - | 2 (Multi-AZ) |
| **Load Balancer** | ALB | - | - | - | 1 (Multi-AZ) |

**Total Estimated Cost**: $800-2000/month

#### ECS Task Sizing Guidelines

**CPU and Memory Allocation:**

| Service | Min CPU | Min RAM | Recommended CPU | Recommended RAM |
|---------|---------|---------|-----------------|-----------------|
| Web | 256 (0.25 vCPU) | 512 MB | 1024 (1 vCPU) | 2048 MB |
| Searcher | 256 | 512 MB | 1024 | 2048 MB |
| Indexer | 256 | 512 MB | 1024 | 2048 MB |
| AI Service | 512 | 1024 MB | 2048 (2 vCPU) | 4096 MB |
| Connectors | 256 | 512 MB | 512 (0.5 vCPU) | 1024 MB |

**Scaling Guidelines:**

- **< 10 users**: Use minimum configuration (1 task per service)
- **10-100 users**: Scale to 2 tasks per service, upgrade DB to r5.large
- **100-1000 users**: Scale to 3-5 tasks per service, use Multi-AZ DB
- **1000+ users**: Implement auto-scaling, consider dedicated indexer cluster

#### Database Sizing

**Document Count Estimates:**

| Documents | PostgreSQL Instance | Storage | Notes |
|-----------|-------------------|---------|-------|
| < 10,000 | db.t3.micro | 20 GB | Testing only |
| 10,000 - 100,000 | db.t3.small | 50 GB | Small teams |
| 100,000 - 1M | db.r5.large | 100-200 GB | Medium enterprise |
| 1M - 5M | db.r5.xlarge | 200-500 GB | Large enterprise |
| 5M+ | db.r5.2xlarge+ | 500 GB+ | Consider sharding |

**Storage Growth Rate**: ~2-5 MB per document (including content, metadata, embeddings)

#### Network Data Transfer

- **Inbound**: Free (data ingestion from connectors)
- **Outbound**: $0.09/GB (search results, API responses)
- **Inter-AZ**: $0.01/GB (between ECS tasks)

Estimate **50-200 GB/month** outbound for typical usage.

---

## Security & Networking

### Docker Compose Security

#### Network Isolation

- All services communicate on isolated `omni-network` bridge network
- Only Caddy exposes ports to the host (80, 443)
- Database and Redis not accessible from outside the Docker network
- Inter-service communication uses service names (DNS resolution)

#### Data Encryption

- **In Transit**:
  - Caddy handles TLS termination
  - Automatic HTTPS via Let's Encrypt (when domain configured)
  - Service-to-service communication within Docker network (unencrypted)

- **At Rest**:
  - PostgreSQL volume encryption via host filesystem
  - OAuth tokens encrypted with `ENCRYPTION_KEY`
  - Session data encrypted with `SESSION_SECRET`

#### Secret Management

- Environment variables stored in `.env` file
- **Best Practice**: Use Docker secrets for production
  ```bash
  echo "my-db-password" | docker secret create db_password -
  ```
- Never commit `.env` to version control

#### Firewall Configuration

Recommended `ufw` rules for Docker host:

```bash
# Allow SSH
ufw allow 22/tcp

# Allow HTTP/HTTPS
ufw allow 80/tcp
ufw allow 443/tcp

# Deny all other inbound
ufw default deny incoming
ufw default allow outgoing

# Enable firewall
ufw enable
```

### AWS Security

#### Network Architecture

**Multi-Layer Security:**

```
Internet (0.0.0.0/0)
    ↓ (ports 80, 443)
┌─────────────────────────────────────────┐
│  ALB (Public Subnets)                    │
│  Security Group: Allow 80, 443          │
└─────────────────┬───────────────────────┘
                  ↓ (port 3000)
┌─────────────────────────────────────────┐
│  ECS Tasks (Private Subnets)             │
│  Security Group: Allow 3000 from ALB     │
│                  Allow inter-service     │
└────┬────────────────────────┬───────────┘
     ↓ (port 5432)            ↓ (port 6379)
┌────────────────┐      ┌────────────────┐
│  RDS/ParadeDB  │      │     Redis      │
│  Private Subnet│      │  Private Subnet│
│  SG: 5432/ECS  │      │  SG: 6379/ECS  │
└────────────────┘      └────────────────┘
```

#### Security Groups

**ALB Security Group:**
```
Inbound:
- Port 80 (HTTP) from 0.0.0.0/0
- Port 443 (HTTPS) from 0.0.0.0/0

Outbound:
- Port 3000 to ECS Security Group
```

**ECS Security Group:**
```
Inbound:
- Port 3000 from ALB Security Group
- Ports 3001-3003, 4001-4003 from self (inter-service)

Outbound:
- All traffic (for external API calls)
```

**Database Security Group:**
```
Inbound:
- Port 5432 from ECS Security Group

Outbound:
- None
```

**Redis Security Group:**
```
Inbound:
- Port 6379 from ECS Security Group

Outbound:
- None
```

#### IAM Roles & Policies

**ECS Task Execution Role** (for infrastructure):
- `AmazonECSTaskExecutionRolePolicy`
- Read secrets from Secrets Manager
- Pull images from ECR/GHCR
- Write logs to CloudWatch

**ECS Task Role** (for application):
- Invoke AWS Bedrock models (if using Bedrock provider)
- Read/write S3 content bucket
- Read/write S3 batch inference bucket
- Assume Bedrock batch inference role

**Principle of Least Privilege**: Each role has only required permissions.

#### Data Encryption

- **At Rest**:
  - RDS: AES-256 encryption enabled by default
  - Secrets Manager: Automatic encryption
  - S3: Server-side encryption (SSE-S3)
  - EBS volumes: Encrypted (for ParadeDB)

- **In Transit**:
  - HTTPS/TLS between clients and ALB
  - TLS between ALB and ECS tasks
  - TLS to RDS (forced via `ssl_mode=require`)
  - TLS to Redis (ElastiCache encryption in transit)

#### Secrets Management

All sensitive values stored in AWS Secrets Manager:
- Database password
- Session secret
- Encryption key/salt
- Jina API key
- OAuth client secrets

**Rotation**: Secrets can be rotated via AWS Secrets Manager rotation lambdas.

#### Compliance

**Features Supporting Compliance:**
- Encryption at rest and in transit (GDPR, HIPAA)
- Audit logging via CloudWatch (SOC 2)
- VPC isolation (PCI-DSS network segmentation)
- IAM role-based access control

**Customer Responsibilities:**
- Configure backup retention policies
- Enable CloudTrail for API logging
- Implement application-level audit logs
- Regular security patching

---

## Scaling Considerations

### Docker Compose Scaling

Docker Compose is designed for single-host deployments. Scaling options:

#### Vertical Scaling (Recommended)

Increase host machine resources:

```bash
# Upgrade CPU/RAM/disk
# Restart services
docker compose restart
```

#### Horizontal Scaling (Limited)

Scale individual services:

```bash
# Scale searcher to 3 instances
docker compose up -d --scale searcher=3
```

**Limitations:**
- Load balancing requires additional configuration
- Shared volumes can cause conflicts
- Better suited for stateless services only

#### When to Migrate to Kubernetes/ECS

Consider migration when:
- Need > 5 concurrent search users
- Indexing > 1M documents
- Require high availability (99.9%+ uptime)
- Need geographic distribution

### AWS Terraform Scaling

#### Horizontal Scaling (Recommended)

**Auto-Scaling Configuration** (not included in base Terraform, can be added):

```hcl
resource "aws_appautoscaling_target" "ecs_target" {
  max_capacity       = 10
  min_capacity       = 2
  resource_id        = "service/${var.ecs_cluster_name}/${var.service_name}"
  scalable_dimension = "ecs:service:DesiredCount"
  service_namespace  = "ecs"
}

resource "aws_appautoscaling_policy" "ecs_policy" {
  name               = "cpu-auto-scaling"
  policy_type        = "TargetTrackingScaling"
  resource_id        = aws_appautoscaling_target.ecs_target.resource_id
  scalable_dimension = aws_appautoscaling_target.ecs_target.scalable_dimension
  service_namespace  = aws_appautoscaling_target.ecs_target.service_namespace

  target_tracking_scaling_policy_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ECSServiceAverageCPUUtilization"
    }
    target_value = 70.0
  }
}
```

**Manual Scaling**:

Update `terraform.tfvars`:
```hcl
ecs_desired_count = 3  # Increase from 1 to 3
```

Apply changes:
```bash
terraform apply
```

#### Vertical Scaling

**Increase Task Resources**:

Update `terraform.tfvars`:
```hcl
ecs_task_cpu    = "2048"  # 2 vCPU
ecs_task_memory = "4096"  # 4 GB
```

**Upgrade Database**:

```hcl
db_instance_class = "db.r5.xlarge"  # From db.r5.large
```

**Upgrade Cache**:

```hcl
redis_node_type = "cache.r5.xlarge"  # From cache.r5.large
```

#### Database Scaling

**Read Replicas** (for high read load):

Add to RDS module:
```hcl
resource "aws_db_instance" "read_replica" {
  replicate_source_db = aws_db_instance.main.id
  instance_class      = "db.r5.large"
  publicly_accessible = false
}
```

Configure read-only queries to use replica endpoint.

**Sharding** (for > 10M documents):

Consider:
- Time-based sharding (recent vs. historical)
- Source-based sharding (separate DB per data source)
- Elasticsearch migration for full-text search

#### Multi-Region Deployment

For global deployment:

1. Deploy Terraform stack in multiple regions
2. Use Route 53 for geographic routing
3. Replicate S3 content cross-region
4. Sync user data via DynamoDB Global Tables or custom replication

---

## Troubleshooting

### Common Issues

#### Docker Compose

**Issue: Services fail to start**

```bash
# Check service status
docker compose ps

# View logs for specific service
docker compose logs web

# View all logs
docker compose logs -f
```

Common causes:
- Missing environment variables (check `.env`)
- Port conflicts (another process using port 80/443)
- Database not ready (wait for health check)

**Issue: Database connection errors**

```bash
# Check PostgreSQL health
docker compose exec postgres pg_isready -U omni

# Verify credentials
docker compose exec postgres psql -U omni -d omni -c "SELECT 1"

# Check connection from web service
docker compose exec web env | grep DATABASE
```

**Issue: Out of disk space**

```bash
# Check disk usage
df -h

# Remove unused volumes
docker volume prune

# Remove unused images
docker image prune -a
```

**Issue: vLLM fails to start (GPU)**

```bash
# Check GPU availability
nvidia-smi

# Verify Docker GPU runtime
docker run --rm --gpus all nvidia/cuda:11.8.0-base-ubuntu22.04 nvidia-smi

# Check vLLM logs
docker compose logs vllm
```

If GPU not available, use `LLM_PROVIDER=anthropic` or `bedrock` instead.

**Issue: Migrations fail**

```bash
# Check migrator logs
docker compose logs migrator

# Manually run migrations
docker compose run --rm migrator

# Reset database (WARNING: deletes all data)
docker compose down -v
docker compose up -d
```

#### AWS Terraform

**Issue: Terraform apply fails**

```bash
# Enable detailed logging
export TF_LOG=DEBUG
terraform apply

# Common causes:
# - Insufficient IAM permissions
# - Resource limits (VPC limit, EIP limit)
# - Invalid variables (check terraform.tfvars)
```

**Issue: ECS tasks fail to start**

```bash
# View task failures
aws ecs describe-services \
  --cluster $(terraform output -raw ecs_cluster_name) \
  --services omni-web

# Check task logs
aws logs tail $(terraform output -raw log_group_name) --follow

# Common causes:
# - Image pull errors (check ECR/GHCR access)
# - Invalid secrets (check Secrets Manager)
# - Insufficient task resources
```

**Issue: Database connection timeout**

```bash
# Check security group rules
aws ec2 describe-security-groups \
  --group-ids $(terraform output -raw db_security_group_id)

# Verify RDS endpoint
aws rds describe-db-instances \
  --db-instance-identifier $(terraform output -raw db_instance_id)

# Test connection from ECS task
aws ecs execute-command \
  --cluster $(terraform output -raw ecs_cluster_name) \
  --task <task-id> \
  --command "nc -zv $(terraform output -raw database_endpoint) 5432" \
  --interactive
```

**Issue: High costs**

```bash
# Check resource usage
aws ce get-cost-and-usage \
  --time-period Start=2025-01-01,End=2025-01-31 \
  --granularity MONTHLY \
  --metrics BlendedCost

# Common cost drivers:
# - NAT Gateway data transfer
# - RDS instance running 24/7
# - ECS tasks over-provisioned
# - CloudWatch Logs retention too long
```

**Cost optimization tips:**
- Use ParadeDB on ECS instead of RDS (40-60% savings)
- Reduce `ecs_desired_count` during off-hours
- Enable CloudWatch Logs expiration
- Use Graviton2 instances (ARM) for 20% savings

**Issue: Application unreachable**

```bash
# Check ALB health
aws elbv2 describe-target-health \
  --target-group-arn $(terraform output -raw target_group_arn)

# Verify DNS
dig $(terraform output -raw custom_domain)

# Check SSL certificate
aws acm describe-certificate \
  --certificate-arn $(terraform output -raw ssl_certificate_arn)
```

### Health Check Endpoints

All services expose `/health` endpoints:

```bash
# Web
curl http://localhost:3000/health

# Searcher
curl http://localhost:3001/health

# Indexer
curl http://localhost:3002/health

# AI Service
curl http://localhost:3003/health
```

Expected response: `200 OK` with `{"status": "healthy"}`

### Log Locations

**Docker Compose:**
```bash
# All services
docker compose logs -f

# Specific service
docker compose logs -f web

# Last 100 lines
docker compose logs --tail=100 web
```

**AWS:**
```bash
# View all logs
aws logs tail /ecs/omni-<customer-name> --follow

# Filter by service
aws logs tail /ecs/omni-<customer-name> \
  --filter-pattern "web" --follow

# Export logs
aws logs get-log-events \
  --log-group-name /ecs/omni-<customer-name> \
  --log-stream-name <stream-name> > logs.txt
```

### Performance Monitoring

**Docker Compose:**
```bash
# Resource usage
docker stats

# Disk usage
docker system df
```

**AWS:**
```bash
# ECS metrics
aws cloudwatch get-metric-statistics \
  --namespace AWS/ECS \
  --metric-name CPUUtilization \
  --dimensions Name=ServiceName,Value=omni-web \
  --start-time 2025-01-01T00:00:00Z \
  --end-time 2025-01-04T00:00:00Z \
  --period 3600 \
  --statistics Average

# RDS metrics
aws cloudwatch get-metric-statistics \
  --namespace AWS/RDS \
  --metric-name DatabaseConnections \
  --dimensions Name=DBInstanceIdentifier,Value=<instance-id> \
  --start-time 2025-01-01T00:00:00Z \
  --end-time 2025-01-04T00:00:00Z \
  --period 3600 \
  --statistics Average
```

### Getting Help

- **Documentation**: [https://docs.omni.example](https://docs.omni.example) (update with actual docs URL)
- **GitHub Issues**: [https://github.com/getomnico/omni/issues](https://github.com/getomnico/omni/issues)
- **Community Slack**: [https://omni-community.slack.com](https://omni-community.slack.com) (if available)
- **Email Support**: support@omni.example (update with actual support email)

---

## Appendix

### Generating Secure Secrets

**Session Secret (32 characters):**
```bash
openssl rand -base64 32
```

**Encryption Key (32 characters minimum):**
```bash
openssl rand -base64 32
```

**Encryption Salt (16 characters minimum):**
```bash
openssl rand -base64 16
```

**Database Password (strong):**
```bash
openssl rand -base64 24
```

### Docker Compose Command Reference

```bash
# Start all services
docker compose up -d

# Stop all services
docker compose down

# Restart a service
docker compose restart web

# View logs
docker compose logs -f web

# Execute command in container
docker compose exec web sh

# Scale a service
docker compose up -d --scale searcher=3

# Rebuild and start
docker compose up -d --build

# Remove all volumes (WARNING: data loss)
docker compose down -v
```

### Terraform Command Reference

```bash
# Initialize
terraform init

# Validate configuration
terraform validate

# Plan changes
terraform plan -out=tfplan

# Apply changes
terraform apply tfplan

# Show current state
terraform show

# List resources
terraform state list

# Output values
terraform output

# Destroy infrastructure
terraform destroy

# Import existing resource
terraform import aws_instance.example i-1234567890abcdef0
```

### AWS CLI Command Reference

```bash
# List ECS services
aws ecs list-services --cluster <cluster-name>

# Describe ECS service
aws ecs describe-services --cluster <cluster-name> --services <service-name>

# List running tasks
aws ecs list-tasks --cluster <cluster-name> --service-name <service-name>

# View task logs
aws logs tail /ecs/<log-group-name> --follow

# Get secret value
aws secretsmanager get-secret-value --secret-id <secret-name>

# List RDS instances
aws rds describe-db-instances

# Create RDS snapshot
aws rds create-db-snapshot --db-instance-identifier <id> --db-snapshot-identifier <snapshot-id>

# List S3 buckets
aws s3 ls

# Sync S3 bucket
aws s3 sync s3://<bucket-name> ./backup
```

---

**End of Deployment Guide**

For the latest version of this guide, visit the [Omni GitHub repository](https://github.com/getomnico/omni).
