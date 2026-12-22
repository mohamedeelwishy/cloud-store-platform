# Cloud Store Platform (E-Commerce Microservices on AWS EKS)

A production-oriented, GitOps-driven e-commerce microservices platform (**Cloud Store Platform**), based on Google Cloud's Online Boutique architecture and engineered for **AWS EKS** with **Terraform**, **Helm**, **ArgoCD**, **Kargo**, **Grafana Alloy**, and **GitHub Actions (OIDC + ECR)**.

## Architecture Overview

![Cloud Store Platform Architecture](docs/img/cloud-store-architecture.svg)

### Microservices & Communication

The application consists of **11 microservices** plus a **Redis** cart store communicating over **gRPC** and **HTTP**:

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

### AWS Infrastructure (Terraform)

Provisioned via modular Terraform in [`terraform/`](./terraform) targeting **`eu-west-1`**:

- **Networking (`modules/vpc`)**: Dedicated VPC (`10.0.0.0/16`), public & private `/20` subnets across 2 AZs, Internet Gateway, a **single NAT Gateway** (`single_nat_gateway = true`) for lab cost optimization, and a free **S3 Gateway VPC Endpoint** so ECR image layer pulls bypass the NAT Gateway.
- **Compute (`modules/eks`)**: EKS `1.31` control plane with restricted API CIDRs (`public_access_cidrs`), 7-day CloudWatch log retention, **EC2 SPOT** Managed Node Group (`t3.medium`, 2–4 nodes) in private subnets, IAM OIDC provider for IRSA (least-privilege ALB Controller & EBS CSI roles), and managed add-ons (`vpc-cni`, `coredns`, `kube-proxy`, `aws-ebs-csi-driver`) set to `PRESERVE`.
- **Container Registry (`modules/ecr`)**: 11 private ECR repositories with **immutable image tags**, scan on push, AES-256 encryption, and lifecycle policies (expire untagged after 2 days, retain last 10 images).
- **CI Security (`github_oidc.tf`)**: Keyless **GitHub Actions OIDC Provider** and least-privilege IAM role (`github-actions-ecr-push`) restricted to `main` branch pushes.

### Observability (Hub-and-Spoke)

- Configured via [`observability/values-alloy.yaml`](./observability/values-alloy.yaml) using **Grafana Alloy** deployed as a `DaemonSet` in the `observability` namespace.
- Ships pod logs to **Loki** (`:3100`) and metrics to **VictoriaMetrics** (`:8428`) on a centralized `observability-hub` over **VPC Peering**.

---

## Repository Structure

```text
.
├── .github/workflows/ci.yml        # Path-filtered matrix build, OIDC login & ECR push
├── argocd/apps.yaml                # ArgoCD Applications (dev & prod)
├── docs/img/                       # Architecture diagram (SVG) & screenshots
├── helm/online-boutique/           # Helm chart (Deployments, Services, probes, resources)
│   ├── values.yaml                 # Base values (ECR registry placeholder, ports, probes)
│   ├── values-dev.yaml             # Dev overrides
│   └── values-prod.yaml            # Prod overrides
├── kargo/kargo-pipeline.yaml       # Kargo Warehouse & dev -> prod promotion Stages
├── observability/values-alloy.yaml # Grafana Alloy spoke agent config
├── src/                            # Microservice source code & Dockerfiles
└── terraform/                      # Modular AWS EKS, VPC, ECR, and GitHub OIDC IaC
```

---

## Prerequisites

- [AWS CLI v2](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html) configured with valid credentials (`aws sts get-caller-identity`)
- [Terraform](https://developer.hashicorp.com/terraform/install) `>= 1.5.0`
- [kubectl](https://kubernetes.io/docs/tasks/tools/) `>= 1.30`
- [Helm](https://helm.sh/docs/intro/install/) `>= 3.14`

---

## Provisioning & Deployment

### 1. Provision AWS Infrastructure with Terraform

```sh
cd terraform
cp terraform.tfvars.example terraform.tfvars   # Set public_access_cidrs = ["YOUR_IP/32"]

terraform init
terraform plan -out=tfplan
terraform apply tfplan
```

### 2. Configure `kubectl`

```sh
aws eks update-kubeconfig --region eu-west-1 --name online-boutique-lab
kubectl get nodes
```

### 3. Deploy the Application (GitOps or Direct Helm)

Before deploying, replace `<AWS_ACCOUNT_ID>` in `helm/online-boutique/values.yaml` and `kargo/kargo-pipeline.yaml` with your AWS account ID, and replace `<HUB_PRIVATE_IP>` in `observability/values-alloy.yaml`.

#### Option A: GitOps with ArgoCD & Kargo

```sh
kubectl apply -f argocd/apps.yaml
kubectl apply -f kargo/kargo-pipeline.yaml
```

#### Option B: Direct Helm Deployment

```sh
helm upgrade --install online-boutique ./helm/online-boutique \
  --namespace dev --create-namespace \
  -f ./helm/online-boutique/values.yaml \
  -f ./helm/online-boutique/values-dev.yaml

helm upgrade --install online-boutique ./helm/online-boutique \
  --namespace prod --create-namespace \
  -f ./helm/online-boutique/values.yaml \
  -f ./helm/online-boutique/values-prod.yaml
```

### 4. Access the Application

- **Local / Dev (`port-forward`)**:
  ```sh
  kubectl port-forward -n dev svc/frontend 8080:8080
  # Open http://localhost:8080
  ```
- **Prod (`LoadBalancer`)**:
  ```sh
  kubectl get svc frontend -n prod -o jsonpath='{.status.loadBalancer.ingress[0].hostname}'
  ```

---

## CI/CD Setup (GitHub Actions + AWS OIDC)

The workflow in [`.github/workflows/ci.yml`](./.github/workflows/ci.yml) uses `dorny/paths-filter` to detect modified services under `src/`, authenticates to AWS via **OIDC**, builds with GitHub Actions layer caching, pushes immutable `${{ github.sha }}` images to **Amazon ECR**, and updates `helm/online-boutique/values.yaml` using `yq` with concurrency control.

Configure the following **GitHub Repository Variables** (`Settings → Secrets and variables → Actions → Variables`):
- `AWS_GITHUB_ACTIONS_ROLE_ARN` *(from `terraform output github_actions_ecr_push_role_arn`)*
- `AWS_REGION` *(e.g. `eu-west-1`)*

---

## Troubleshooting Quick-Reference

```sh
# Check pod status and events
kubectl get pods -n dev
kubectl describe pod <pod-name> -n dev

# Stream logs for a specific microservice
kubectl logs -f deployment/frontend -n dev
kubectl logs -f deployment/checkoutservice -n dev

# Check ArgoCD & Kargo status
kubectl get applications -n argocd
kubectl get stages -n online-boutique

# Check Grafana Alloy agent logs
kubectl logs -n observability -l app.kubernetes.io/name=alloy
```

### Cleanup (Destroy AWS Resources)

```sh
# 1. Remove Kubernetes LoadBalancer services first so AWS NLBs are released
helm uninstall online-boutique -n prod || true
helm uninstall online-boutique -n dev || true

# 2. Destroy Terraform-managed infrastructure
cd terraform
terraform destroy
```

---

## Attribution & License

The microservices application code (`src/`) is based on Google Cloud's open-source [Online Boutique](https://github.com/GoogleCloudPlatform/microservices-demo) project, licensed under the **Apache License 2.0** (see [`LICENSE`](./LICENSE)).

All infrastructure, platform engineering, CI/CD, GitOps, and observability configurations (`terraform/`, `.github/`, `helm/`, `argocd/`, `kargo/`, `observability/`) were designed and implemented independently for this project.
