# Cloud Store Platform (E-Commerce Microservices on AWS EKS)

A clean, logically consistent, cost-optimized GitOps e-commerce microservices platform (**Cloud Store Platform**), based on Google Cloud's Online Boutique architecture and engineered for **AWS EKS** (`eu-west-1`) with **Terraform**, **Helm**, **ArgoCD**, **Kargo**, **Grafana Alloy**, and **GitHub Actions (OIDC + ECR)**.

Supports two clear profiles without rewriting modules:
- **`lab` mode** (`terraform/lab.tfvars.example`): short-lived `terraform apply` / `terraform destroy` sessions (~2–3 hours), cost-optimized well under ~\$10–\$15/month with disciplined teardown.
- **`prod` mode** (`terraform/prod.tfvars.example`): Multi-AZ HA reference design validated via `terraform plan` / `validate`, ready to scale when needed.

## Architecture Overview

![Cloud Store Platform Architecture](docs/img/cloud-store-architecture.svg)

> Source diagram: [`docs/cloud-store-architecture.excalidraw`](./docs/cloud-store-architecture.excalidraw) (updated to EKS `1.35`, Prefix Delegation, unified `online-boutique/*` ECR repos, Kargo-only promotion, and `Private Subnet -> NAT -> IGW` / S3 Gateway Endpoint flows). Re-export the SVG from Excalidraw if you want the raster/SVG preview updated in-repo.

### Key Architecture Flows

- **Outbound pod traffic**: Pods run in **private subnets** — outbound internet access flows **Private Subnet → NAT Gateway (or optional `t4g.nano` Spot NAT Instance) → IGW**.
- **ECR image layer pulls**: Routed through the **free S3 Gateway VPC Endpoint**, bypassing NAT data-processing fees.
- **Observability (Hub-and-Spoke)**: **Grafana Alloy** (`DaemonSet` in `observability`) sends logs to **Loki** (`:3100`) and metrics to **VictoriaMetrics** (`:8428`) on an external `observability-hub` over **VPC Peering** (non-overlapping CIDRs; HTTP plaintext inside private peering for lab, TLS/mTLS or PrivateLink recommended for strict production).
- **Ingress (no `ingress-nginx`)**: Uses **AWS Load Balancer Controller (NLB)** directly in `prod` (`aws-load-balancer-type: external`, `nlb-target-type: ip`, `internet-facing`). Archived/EOL `kubernetes/ingress-nginx` (maintenance ended March 2026) is not used. Future upgrade path: **Kubernetes Gateway API** via AWS Load Balancer Controller.

### Microservices & Communication

The application consists of **11 microservices** plus an in-cluster **Redis** cart store communicating over **gRPC** and **HTTP**:

| Service | Language | Port | Protocol | Health Probe | Key Dependencies (`*_SERVICE_ADDR` / Env) |
| --- | --- | --- | --- | --- | --- |
| `frontend` | Go | `8080` | HTTP | `GET /_healthz` | `productcatalogservice:3550`, `currencyservice:7000`, `cartservice:7070`, `recommendationservice:8080`, `shippingservice:50051`, `checkoutservice:5050`, `adservice:9555` |
| `checkoutservice` | Go | `5050` | gRPC | `grpc.health.v1` | `productcatalogservice:3550`, `shippingservice:50051`, `paymentservice:50051`, `emailservice:8080`, `currencyservice:7000`, `cartservice:7070` |
| `cartservice` | C# (.NET) | `7070` | gRPC | `grpc.health.v1` | `REDIS_ADDR=redis-cart:6379`, `ASPNETCORE_HTTP_PORTS=7070` |
| `redis-cart` | Redis | `6379` | TCP | TCP `:6379` | — |
| `productcatalogservice` | Go | `3550` | gRPC | `grpc.health.v1` | — |
| `currencyservice` | Node.js | `7000` | gRPC | `grpc.health.v1` | — |
| `paymentservice` | Node.js | `50051` | gRPC | `grpc.health.v1` | — |
| `shippingservice` | Go | `50051` | gRPC | `grpc.health.v1` | — |
| `emailservice` | Python | `8080` | gRPC | `grpc.health.v1` | — |
| `recommendationservice` | Python | `8080` | gRPC | `grpc.health.v1` | `PRODUCT_CATALOG_SERVICE_ADDR=productcatalogservice:3550` |
| `adservice` | Java | `9555` | gRPC | `grpc.health.v1` | — |
| `loadgenerator` *(optional)* | Python/Locust | — | Headless | — | `FRONTEND_ADDR=frontend:8080` (disabled by default) |

---

## `lab` vs `prod` Matrix (`eu-west-1` Rough Cost Estimate)

| Dimension | `lab` (`lab.tfvars.example`) | `prod` (`prod.tfvars.example`) |
| --- | --- | --- |
| VPC CIDR | `10.0.0.0/16` (2 AZs, `/20` EKS + `/24` isolated DB `$0`) | `10.20.0.0/16` (2 AZs, `/20` EKS + `/24` isolated DB `$0`) |
| Outbound NAT | Single `t4g.nano` Spot NAT Instance (`use_nat_instance = true`, ~\$0.002/hr) or single NAT GW (~\$0.048/hr) | 1 managed NAT Gateway per AZ (`single_nat_gateway = false`, ~\$0.096/hr) |
| VPC Endpoints | Free **S3 Gateway Endpoint** only | S3 Gateway + 4 Interface VPCEs (`ecr.api`, `ecr.dkr`, `sts`, `ssm`) |
| VPC Flow Logs | `false` (`3` day retention when toggled) | `true` (`30` day retention) |
| EKS Version | `1.35` (standard support; avoids \$0.60/hr extended support) | `1.35` |
| EKS API Endpoint | Public restricted to `YOUR_IP/32` (`enable_private_only_endpoint = false`) | Public restricted to corp VPN CIDR (toggleable to private-only) |
| Control Plane Logs | `[]` in lab (enable `["api","audit","authenticator"]` while debugging) | `["api", "audit", "authenticator"]`, 30-day retention |
| Worker Nodes | `SPOT` `t3.medium` (2–3 nodes, `20 GiB` encrypted `gp3`) | `ON_DEMAND` `t3.medium` / `t3a.medium` (2–6 nodes, `30 GiB` encrypted `gp3`) |
| VPC CNI Pod Density | `ENABLE_PREFIX_DELEGATION=true`, `WARM_PREFIX_TARGET=1` | `ENABLE_PREFIX_DELEGATION=true`, `WARM_PREFIX_TARGET=1` |
| K8s Hardening | `HPA` / `PDB` / `NetworkPolicy` off by default | `HPA` (`frontend`, `checkoutservice`), `PDB`, `NetworkPolicy` enabled |
| Est. Hourly Cost | **~\$0.15–\$0.21/hr** (~\$0.10 EKS + ~\$0.02–\$0.04 Spot nodes + NAT) | Higher continuous HA cost (validated via `plan`/`validate`) |
| Est. Monthly (2–3h/run) | **~\$5–\$15/month** with disciplined `cleanup-aws.sh` + `terraform destroy` | Continuous Multi-AZ production budget |

---

## FinOps Tagging & Cost Optimization

- **Consistent `default_tags`** (`terraform/providers.tf`): `Project`, `Environment`, `Owner`, `ManagedBy = "terraform"`, `CostCenter`, and `Repo` applied automatically to all AWS resources.
- **Standard-support EKS (`1.35`)**: Avoids AWS extended-support surcharge (\$0.60/hr per cluster).
- **VPC CNI Prefix Delegation**: Lifts the ~17-pod ENI ceiling on `t3.medium` nodes so `dev` + `prod` + `argocd` + `kargo` + `alloy` + system add-ons fit cleanly on 2 nodes instead of forcing a 3rd–4th node.
- **NAT savings**: `single_nat_gateway = true` cuts NAT GW cost in half; `use_nat_instance = true` swaps in a `t4g.nano` Spot NAT instance for lab runs.
- **Free S3 Gateway Endpoint**: ECR image layer pulls bypass NAT data-processing fees.
- **ECR lifecycle policies**: Immutable `:sha` tags, `scan_on_push = true`, AES-256, expire untagged after 2 days, retain last 10 images.
- **Secrets**: Optional External Secrets Operator scaffold (`templates/externalsecret.yaml`) targets **AWS SSM Parameter Store Standard (`\$0`)** instead of Secrets Manager (`\$0.40/secret/month`).
- **Remote state (commented template)**: S3 backend uses native Terraform `>= 1.10` `use_lockfile = true` (no DynamoDB table needed).

### Intentionally Deferred (Not Over-Engineered in Lab)

- **Multi-AZ RDS PostgreSQL** (Online Boutique does not use Postgres; empty `/24` isolated DB subnets are scaffolded at `\$0` cost for future expansion)
- **Multi-AZ ElastiCache Redis** (in-cluster `redis-cart` is used in `lab`)
- **Karpenter**, **ExternalDNS**, **Route 53 Hosted Zone**, **paid AWS WAF**, **CloudFront + Proxy Protocol v2**, **Secrets Manager**
- **Private-only EKS API endpoint** (kept toggleable via `enable_private_only_endpoint = false`)
- **Second EKS cluster**, **polyrepo split**
- **Archived `kubernetes/ingress-nginx`** (EOL March 2026 — replaced with AWS Load Balancer Controller NLB; future upgrade path is Gateway API)

---

## CI/CD & Single-Source GitOps Flow

1. **GitHub Actions (`.github/workflows/ci.yml`)**:
   - `validate` (PR & push, no AWS creds): `terraform fmt`, `terraform init -backend=false && validate`, `helm lint`, `helm template` (`dev` + `prod`), `bash -n` on scripts.
   - `test-go` (PR & push touching `src/**`): `go test ./...` for `checkoutservice`, `frontend`, `productcatalogservice`, and `shippingservice`.
   - `build-and-push` (`main` only, ignores `chore(kargo):` commits): authenticates via **AWS OIDC**, pushes immutable `online-boutique/<service>:${{ github.sha }}` images to **Amazon ECR**, and runs **Trivy** (`HIGH,CRITICAL`, non-blocking lab default `TRIVY_EXIT_CODE=0`).
   - CI **never** directly commits to `values.yaml` — eliminating the old Kargo bypass.
2. **Kargo (`kargo/kargo-pipeline.yaml`)**:
   - `Warehouse` watches **all 11 ECR repositories** (`<AWS_ACCOUNT_ID>.dkr.ecr.eu-west-1.amazonaws.com/online-boutique/<service>`).
   - `Stage: dev` updates `values-dev.yaml` → triggers `online-boutique-dev` sync.
   - `Stage: prod` promotes from `dev`, updates `values-prod.yaml` → triggers `online-boutique-prod` sync.
3. **ArgoCD (`argocd/apps.yaml`)**:
   - Explicitly layers `values.yaml` + `values-dev.yaml` (or `values-prod.yaml`).

Configure these **GitHub Repository Variables** (`Settings → Secrets and variables → Actions → Variables`):
- `AWS_GITHUB_ACTIONS_ROLE_ARN` *(from `terraform -chdir=terraform output -raw github_actions_ecr_push_role_arn`)*
- `AWS_REGION` *(e.g. `eu-west-1`)*

---

## Repository Structure

```text
.
├── .github/workflows/ci.yml            # Validate, Go tests, OIDC build/push, Trivy scan
├── argocd/apps.yaml                    # ArgoCD Applications (dev & prod)
├── docs/                               # Architecture diagram (Excalidraw/SVG) & upstream docs
├── helm/online-boutique/               # Helm chart (Deployments, Services, HPA, PDB, NetPol, ESO scaffold)
│   ├── values.yaml                     # Base values (<AWS_ACCOUNT_ID>/online-boutique, securityContext)
│   ├── values-dev.yaml                 # Dev overrides (Kargo-managed tags, IfNotPresent)
│   └── values-prod.yaml                # Prod overrides (NLB annotations, HPA, PDB, NetPol)
├── kargo/kargo-pipeline.yaml           # Kargo Warehouse (all 11 repos) & dev -> prod Stages
├── observability/values-alloy.yaml     # Grafana Alloy DaemonSet (VPC Peering to hub)
├── scripts/cleanup-aws.sh              # Dry-run/execute teardown & orphan audit helper
├── setup-moto-sandbox.sh               # Local Moto sandbox setup (preserved)
├── src/                                # Upstream Online Boutique source code & Dockerfiles
└── terraform/                          # Modular AWS VPC, EKS, ECR, GitHub OIDC IaC
    ├── lab.tfvars.example
    ├── prod.tfvars.example
    └── terraform.tfvars.example
```

---

## Prerequisites

- [AWS CLI v2](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html) + `jq`
- [Terraform](https://developer.hashicorp.com/terraform/install) `>= 1.10.0`
- [kubectl](https://kubernetes.io/docs/tasks/tools/) `>= 1.32`
- [Helm](https://helm.sh/docs/intro/install/) `>= 3.14`

---

## Quickstart & Teardown

### 1. Provision Infrastructure (Lab)

```sh
cd terraform
cp lab.tfvars.example terraform.tfvars   # Replace YOUR_IP/32 with your public IP

terraform init
terraform plan -out=tfplan
terraform apply tfplan
```

### 2. Configure `kubectl`

```sh
aws eks update-kubeconfig --region eu-west-1 --name online-boutique-lab
kubectl get nodes
```

### 3. Deploy (GitOps or Direct Helm)

Replace `<AWS_ACCOUNT_ID>` in `helm/online-boutique/values.yaml` and `kargo/kargo-pipeline.yaml`, and `<HUB_PRIVATE_IP>` in `observability/values-alloy.yaml`.

```sh
# Option A: GitOps with ArgoCD & Kargo
kubectl apply -f argocd/apps.yaml
kubectl apply -f kargo/kargo-pipeline.yaml

# Option B: Direct Helm
# Note: values.yaml uses "unpinned-set-by-kargo" placeholders. Deploying directly before Kargo
# promotes real ECR tags will hit ImagePullBackOff unless you pass real immutable SHA tags
# (e.g., --set services.<name>.tag=<sha> or via a values override file).
helm upgrade --install online-boutique ./helm/online-boutique \
  --namespace dev --create-namespace \
  -f ./helm/online-boutique/values.yaml \
  -f ./helm/online-boutique/values-dev.yaml
```

### 4. Safe Teardown & Orphan Audit

Always clear Kubernetes `LoadBalancer` services **before** `terraform destroy` so AWS NLBs do not block VPC teardown or keep billing:

```sh
# Dry-run audit (safe default)
./scripts/cleanup-aws.sh --region eu-west-1

# Delete dev/prod LoadBalancer services & wait for NLBs to clear
./scripts/cleanup-aws.sh --execute --region eu-west-1

# Destroy Terraform-managed resources
terraform -chdir=terraform destroy

# Re-run dry-run audit to confirm zero orphaned NLBs, NAT GWs, EIPs, EBS volumes, or EC2 instances
./scripts/cleanup-aws.sh --region eu-west-1
```

---

## Note on Upstream Docs (`docs/`)

The following files under `docs/` are inherited from upstream Google Cloud Online Boutique and reference Skaffold/GKE rather than this AWS EKS implementation:
- `docs/cloudshell-tutorial.md`
- `docs/development-guide.md`
- `docs/deploystack.md`
- `docs/purpose.md`
- `docs/product-requirements.md`

---

## Attribution & License

The microservices application code (`src/`) is based on Google Cloud's open-source [Online Boutique](https://github.com/GoogleCloudPlatform/microservices-demo) project, licensed under the **Apache License 2.0** (see [`LICENSE`](./LICENSE)).

All AWS infrastructure, CI/CD, GitOps, Helm hardening, observability, and teardown tooling (`terraform/`, `.github/`, `helm/`, `argocd/`, `kargo/`, `observability/`, `scripts/`) are tailored for this platform repository.
