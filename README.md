# Cloud Store Platform (E-Commerce Microservices on AWS EKS)

A production-ready, GitOps-driven e-commerce microservices platform (**Cloud Store Platform**), based on Google's Online Boutique architecture and engineered for **AWS EKS** with **Terraform**, **Helm**, **ArgoCD**, **Kargo**, **Prometheus/Grafana**, and **GitHub Actions**.

---

## Architecture Overview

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

Provisioned via modular Terraform in [`terraform/`](./terraform):

- **Networking (`modules/vpc`)**: Dedicated VPC (`10.0.0.0/16`), 2 public subnets + 2 private subnets across 2 AZs, Internet Gateway, and a **single NAT Gateway** (`single_nat_gateway = true`) to minimize AWS lab costs.
- **Compute (`modules/eks`)**: EKS `1.31` control plane with 7-day CloudWatch log retention, Managed Node Group (`t3.medium`, 2–4 nodes) in private subnets, IAM OIDC provider for IRSA, and managed add-ons (`vpc-cni`, `coredns`, `kube-proxy`, `aws-ebs-csi-driver`).
- **Container Registry (`modules/ecr`)**: Private ECR repositories for all 11 microservices with image scanning on push, AES-256 encryption, and a lifecycle policy retaining the last 10 images.

---

## Repository Structure

```text
.
├── .github/workflows/ci.yml        # Path-filtered Docker build/push & Helm tag updater
├── argocd/apps.yaml                # ArgoCD Applications (dev, prod, kube-prometheus-stack)
├── helm/online-boutique/           # Helm chart (Deployments, Services, probes, resources)
│   ├── values.yaml                 # Base values (ports, env vars, probes, resource limits)
│   ├── values-dev.yaml             # Dev overrides (NodePort, 1 replica)
│   └── values-prod.yaml            # Prod overrides (LoadBalancer, HA replicas)
├── kargo/kargo-pipeline.yaml       # Kargo Warehouse & dev -> prod promotion Stages
├── src/                            # Microservice source code & Dockerfiles
└── terraform/                      # Modular AWS EKS, VPC, ECR, and IAM/OIDC code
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
cp terraform.tfvars.example terraform.tfvars   # Customize region/sizing if needed

terraform init
terraform plan -out=tfplan
terraform apply tfplan
```

### 2. Configure `kubectl`

```sh
aws eks update-kubeconfig --region us-east-1 --name online-boutique-lab
kubectl get nodes
```

### 3. Deploy the Application

#### Option A: Direct Helm Deployment

```sh
# Dev environment (NodePort)
helm upgrade --install online-boutique ./helm/online-boutique \
  --namespace dev --create-namespace \
  -f ./helm/online-boutique/values.yaml \
  -f ./helm/online-boutique/values-dev.yaml

# Prod environment (AWS LoadBalancer)
helm upgrade --install online-boutique ./helm/online-boutique \
  --namespace prod --create-namespace \
  -f ./helm/online-boutique/values.yaml \
  -f ./helm/online-boutique/values-prod.yaml
```

#### Option B: GitOps with ArgoCD & Kargo

```sh
# Ensure ArgoCD and Kargo are installed in the cluster, then apply:
kubectl apply -f argocd/apps.yaml
kubectl apply -f kargo/kargo-pipeline.yaml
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

## CI/CD Setup (GitHub Actions)

The workflow in [`.github/workflows/ci.yml`](./.github/workflows/ci.yml) detects modified services under `src/`, builds and pushes Docker images tagged with `${{ github.sha }}` and `latest`, and updates `helm/online-boutique/values.yaml`.

Configure the following GitHub Repository Secrets before triggering:
- `DOCKERHUB_USERNAME`
- `DOCKERHUB_TOKEN`

---

## Troubleshooting Quick-Reference

```sh
# Check pod status and events
kubectl get pods -n dev
kubectl describe pod <pod-name> -n dev

# Stream logs for a specific microservice
kubectl logs -f deployment/frontend -n dev
kubectl logs -f deployment/checkoutservice -n dev

# Verify service endpoints and DNS resolution
kubectl get endpoints -n dev

# Check ArgoCD application sync health
kubectl get applications -n argocd

# Access Grafana (monitoring namespace)
kubectl port-forward -n monitoring svc/monitoring-stack-grafana 3000:80
```

### Cleanup (Destroy AWS Resources)

To avoid ongoing AWS charges when finished with the lab:

```sh
# 1. Delete Kubernetes Services of type LoadBalancer first so AWS ELBs are released
helm uninstall online-boutique -n prod || true
helm uninstall online-boutique -n dev || true

# 2. Destroy Terraform-managed infrastructure
cd terraform
terraform destroy
```
