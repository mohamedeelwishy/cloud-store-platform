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
  TO_DELETE=()
  TARGET_HOSTNAMES=()
  TARGET_ARNS=()

  for ns in "${NAMESPACES[@]}"; do
    LB_JSON=$(kubectl get svc -n "$ns" -o json 2>/dev/null \
      | jq -c '[.items[] | select(.spec.type == "LoadBalancer") | {name: .metadata.name, hostnames: ((.status.loadBalancer.ingress // []) | map(.hostname) | map(select(. != null)))}]' || echo '[]')
    COUNT=$(echo "$LB_JSON" | jq 'length')
    if [[ "$COUNT" -gt 0 ]]; then
      FOUND_LB=1
      while IFS= read -r entry; do
        svc=$(echo "$entry" | jq -r '.name')
        echo "  - Found LoadBalancer service: ${ns}/${svc}"
        TO_DELETE+=("${ns}/${svc}")
        while IFS= read -r hn; do
          [[ -n "$hn" ]] && TARGET_HOSTNAMES+=("$hn")
        done < <(echo "$entry" | jq -r '.hostnames[]?')
        if ! $EXECUTE; then
          echo "    [DRY-RUN] Would run: kubectl delete svc ${svc} -n ${ns} --wait=true"
        fi
      done < <(echo "$LB_JSON" | jq -c '.[]')
    fi
  done

  if [[ "$FOUND_LB" -eq 0 ]]; then
    echo "  None found (or cluster unreachable)."
  elif $EXECUTE; then
    # Capture specific ELBv2 ARNs BEFORE deleting the Kubernetes services.
    ALL_LBS_JSON=$(aws elbv2 describe-load-balancers --region "$REGION" --output json 2>/dev/null || echo '{"LoadBalancers":[]}')
    if [[ "${#TARGET_HOSTNAMES[@]}" -gt 0 ]]; then
      HOSTNAMES_JSON=$(printf '%s\n' "${TARGET_HOSTNAMES[@]}" | jq -R . | jq -s .)
      while IFS= read -r arn; do
        [[ -n "$arn" ]] && TARGET_ARNS+=("$arn")
      done < <(echo "$ALL_LBS_JSON" | jq -r --argjson hosts "$HOSTNAMES_JSON" '.LoadBalancers[] | select(.DNSName as $d | $hosts | index($d)) | .LoadBalancerArn')
    fi

    # Fallback: filter by elbv2.k8s.aws/cluster tag starting with "online-boutique-".
    if [[ "${#TARGET_ARNS[@]}" -eq 0 ]]; then
      ALL_ARNS=$(echo "$ALL_LBS_JSON" | jq -r '.LoadBalancers[].LoadBalancerArn')
      if [[ -n "$ALL_ARNS" ]]; then
        # shellcheck disable=SC2086
        while IFS= read -r arn; do
          [[ -n "$arn" ]] && TARGET_ARNS+=("$arn")
        done < <(aws elbv2 describe-tags --region "$REGION" --resource-arns $ALL_ARNS --output json 2>/dev/null \
          | jq -r --arg p "${ECR_PREFIX}-" '.TagDescriptions[] | select(.Tags[]? | .Key == "elbv2.k8s.aws/cluster" and (.Value | startswith($p))) | .ResourceArn' || true)
      fi
    fi

    for target in "${TO_DELETE[@]}"; do
      ns="${target%%/*}"
      svc="${target#*/}"
      echo "    Deleting ${ns}/${svc}..."
      kubectl delete svc "$svc" -n "$ns" --wait=true
    done

    if [[ "${#TARGET_ARNS[@]}" -eq 0 ]]; then
      echo "  No matching AWS load balancers found for this project."
    else
      echo "  Waiting up to 120s for ${#TARGET_ARNS[@]} project AWS load balancer(s) to finish deprovisioning..."
      for _ in $(seq 1 24); do
        REMAINING=0
        for arn in "${TARGET_ARNS[@]}"; do
          if aws elbv2 describe-load-balancers --region "$REGION" --load-balancer-arns "$arn" >/dev/null 2>&1; then
            REMAINING=$((REMAINING + 1))
          fi
        done
        if [[ "$REMAINING" -eq 0 ]]; then
          echo "  All matching project load balancers cleared."
          break
        fi
        echo "  Still waiting (${REMAINING} matching load balancer(s) remaining)..."
        sleep 5
      done
    fi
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

