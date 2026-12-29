#!/usr/bin/env bash
set -euo pipefail

# Teardown safety & orphaned-resource audit helper for cloud-store-platform.
# Dry-run by default: pass --execute to delete K8s LoadBalancer services before `terraform destroy`.
# Requires: aws (CLI v2), jq; kubectl (optional, only for step 1).

REGION="${AWS_REGION:-eu-west-1}"
ECR_PREFIX="online-boutique"
EXECUTE=false
NAMESPACES=("dev" "prod")

usage() {
  cat <<EOF
Usage: $(basename "$0") [--execute] [--region <aws-region>]

Options:
  --execute          Delete Kubernetes LoadBalancer services in dev/prod and wait for NLBs to clear.
                     Without this flag, the script runs in dry-run audit mode only.
  --region <region>  AWS region to audit (default: ${REGION}).
  -h, --help         Show this help text.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --execute)
      EXECUTE=true
      shift
      ;;
    --region)
      REGION="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "[ERROR] Unknown argument: $1" >&2
      usage
      exit 1
      ;;
  esac
done

for cmd in aws jq; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "[ERROR] Required command not found: $cmd" >&2
    exit 1
  fi
done

echo "================================================================="
echo " Cloud Store Platform — Teardown Safety & Orphan Audit"
echo " Region: ${REGION} | Mode: $(if $EXECUTE; then echo 'EXECUTE'; else echo 'DRY-RUN'; fi)"
echo "================================================================="

# -----------------------------------------------------------------------------
# Step 1: Check / delete Kubernetes LoadBalancer services before terraform destroy
# -----------------------------------------------------------------------------
echo ""
echo "[1/2] Checking Kubernetes LoadBalancer services (namespaces: ${NAMESPACES[*]})..."
if command -v kubectl >/dev/null 2>&1; then
  FOUND_LB=0
  for ns in "${NAMESPACES[@]}"; do
    LB_SVCS=$(kubectl get svc -n "$ns" -o json 2>/dev/null \
      | jq -r '.items[] | select(.spec.type == "LoadBalancer") | .metadata.name' || true)
    if [[ -n "$LB_SVCS" ]]; then
      FOUND_LB=1
      while IFS= read -r svc; do
        echo "  - Found LoadBalancer service: ${ns}/${svc}"
        if $EXECUTE; then
          echo "    Deleting ${ns}/${svc}..."
          kubectl delete svc "$svc" -n "$ns" --wait=true
        else
          echo "    [DRY-RUN] Would run: kubectl delete svc ${svc} -n ${ns} --wait=true"
        fi
      done <<< "$LB_SVCS"
    fi
  done

  if [[ "$FOUND_LB" -eq 0 ]]; then
    echo "  None found (or cluster unreachable)."
  elif $EXECUTE; then
    echo "  Waiting up to 120s for AWS NLBs/ALBs to finish deprovisioning..."
    for _ in $(seq 1 24); do
      ACTIVE_LBS=$(aws elbv2 describe-load-balancers --region "$REGION" \
        --query 'LoadBalancers[].LoadBalancerArn' --output json | jq 'length')
      if [[ "$ACTIVE_LBS" -eq 0 ]]; then
        echo "  All load balancers cleared."
        break
      fi
      echo "  Still waiting (${ACTIVE_LBS} load balancer(s) remaining)..."
      sleep 5
    done
  else
    echo "  Re-run with --execute to delete them before running: terraform -chdir=terraform destroy"
  fi
else
  echo "  [WARN] kubectl not found; skipping Kubernetes LoadBalancer service cleanup."
fi

# -----------------------------------------------------------------------------
# Step 2: Audit AWS region for orphaned billable resources
# -----------------------------------------------------------------------------
echo ""
echo "[2/2] Auditing AWS region '${REGION}' for potentially orphaned resources..."

echo "  -> Load Balancers (NLB/ALB):"
aws elbv2 describe-load-balancers --region "$REGION" --output json \
  | jq -r '.LoadBalancers[] | "     - \(.LoadBalancerName) (\(.Type), \(.State.Code))"' \
  | sed '/^$/d' || true

echo "  -> NAT Gateways (non-deleted):"
aws ec2 describe-nat-gateways --region "$REGION" --output json \
  | jq -r '.NatGateways[] | select(.State != "deleted") | "     - \(.NatGatewayId) (\(.State))"' \
  | sed '/^$/d' || true

echo "  -> Unattached Elastic IPs:"
aws ec2 describe-addresses --region "$REGION" --output json \
  | jq -r '.Addresses[] | select(.AssociationId == null) | "     - \(.AllocationId) (\(.PublicIp))"' \
  | sed '/^$/d' || true

echo "  -> Available (unattached) EBS Volumes:"
aws ec2 describe-volumes --region "$REGION" --filters Name=status,Values=available --output json \
  | jq -r '.Volumes[] | "     - \(.VolumeId) (\(.Size) GiB, \(.VolumeType))"' \
  | sed '/^$/d' || true

echo "  -> EC2 Instances (running/stopped):"
aws ec2 describe-instances --region "$REGION" \
  --filters Name=instance-state-name,Values=running,stopped,pending,stopping --output json \
  | jq -r '.Reservations[].Instances[] | "     - \(.InstanceId) (\(.InstanceType), \(.State.Name)) Name=\((.Tags // [] | map(select(.Key == "Name").Value) | first) // "unnamed")"' \
  | sed '/^$/d' || true

echo "  -> ECR Image Counts (prefix: ${ECR_PREFIX}/):"
REPOS=$(aws ecr describe-repositories --region "$REGION" --output json 2>/dev/null \
  | jq -r --arg p "${ECR_PREFIX}/" '.repositories[] | select(.repositoryName | startswith($p)) | .repositoryName' || true)
if [[ -n "$REPOS" ]]; then
  while IFS= read -r repo; do
    COUNT=$(aws ecr list-images --region "$REGION" --repository-name "$repo" --output json \
      | jq '.imageIds | length')
    echo "     - ${repo}: ${COUNT} image(s)"
  done <<< "$REPOS"
else
  echo "     (none found)"
fi

echo ""
echo "[DONE] Audit complete. Next step after clearing NLBs: terraform -chdir=terraform destroy"

