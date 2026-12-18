#!/usr/bin/env bash
set -euo pipefail

export AWS_PROFILE=local
export AWS_ENDPOINT_URL=http://localhost:5000
export AWS_DEFAULT_REGION=eu-west-1
export AWS_PAGER=""

echo "[INFO] Verifying Moto endpoint and local profile..."
aws sts get-caller-identity >/dev/null

# 1. Local Workspace & Config Files
mkdir -p ./test-deploy/manifests ./test-deploy/helm ./test-deploy/logs

cat << 'EOF' > ./aws-config.conf
REGION="eu-west-1"
PROJECT="microservices-lab"
TFSTATE_BUCKET="microservices-tfstate-2026"
BACKUP_BUCKET="microservices-backups-2026"
ECR_REPO="online-boutique/frontend"
EOF

cat << 'EOF' > ./s3-tfstate-policy.json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "TfStateBucketAccess",
      "Effect": "Allow",
      "Action": ["s3:ListBucket", "s3:GetObject", "s3:PutObject"],
      "Resource": [
        "arn:aws:s3:::microservices-tfstate-2026",
        "arn:aws:s3:::microservices-tfstate-2026/*"
      ]
    }
  ]
}
EOF

cat << 'EOF' > ./test-deploy/manifests/frontend-deployment.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: frontend
  namespace: online-boutique
spec:
  replicas: 2
EOF

cat << 'EOF' > ./test-deploy/helm/values.yaml
image:
  repository: online-boutique/frontend
  tag: "v1.4.2"
EOF

echo "2026-12-14T16:00:00Z [INFO] Ingress controller healthy" > ./test-deploy/logs/ingress.log

# 2. S3 Buckets & Nested Prefixes (Idempotent)
for BUCKET in microservices-tfstate-2026 microservices-backups-2026; do
  if ! aws s3api head-bucket --bucket "$BUCKET" 2>/dev/null; then
    aws s3 mb "s3://$BUCKET" --region eu-west-1
    echo "[INFO] Created bucket: $BUCKET"
  else
    echo "[INFO] Bucket already exists: $BUCKET"
  fi
done

aws s3 sync ./test-deploy/ s3://microservices-tfstate-2026/ --quiet
echo '{"version": 4, "serial": 12}' | aws s3 cp - s3://microservices-tfstate-2026/env/prod/terraform.tfstate
aws s3 cp ./test-deploy/helm/values.yaml s3://microservices-backups-2026/helm/values-backup.yaml --quiet

# 3. IAM Users, Groups & Policies (Idempotent)
for GROUP in EKS-Admins Developers; do
  aws iam create-group --group-name "$GROUP" >/dev/null 2>&1 || true
done

for USER in ci-deployer devops-junior; do
  aws iam create-user --user-name "$USER" >/dev/null 2>&1 || true
done

aws iam add-user-to-group --user-name ci-deployer --group-name EKS-Admins
aws iam add-user-to-group --user-name devops-junior --group-name Developers

POLICY_ARN="arn:aws:iam::123456789012:policy/MicroservicesTfStatePolicy"
if ! aws iam get-policy --policy-arn "$POLICY_ARN" >/dev/null 2>&1; then
  POLICY_ARN=$(aws iam create-policy \
    --policy-name MicroservicesTfStatePolicy \
    --policy-document file://s3-tfstate-policy.json \
    --query 'Policy.Arn' --output text)
fi

aws iam attach-group-policy --group-name EKS-Admins --policy-arn "$POLICY_ARN"
aws iam attach-user-policy --user-name ci-deployer --policy-arn "arn:aws:iam::aws:policy/AmazonEC2ReadOnlyAccess"
aws iam put-user-policy \
  --user-name devops-junior \
  --policy-name InlineReadOnlyS3 \
  --policy-document '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Action":"s3:Get*","Resource":"*"}]}'

# 4. ECR Repository (Idempotent)
if ! aws ecr describe-repositories --repository-names online-boutique/frontend >/dev/null 2>&1; then
  aws ecr create-repository \
    --repository-name online-boutique/frontend \
    --image-tag-mutability IMMUTABLE >/dev/null
  echo "[INFO] Created ECR repo: online-boutique/frontend"
fi

# 5. EC2 Instances across Production & Staging (Idempotent check by Project tag)
EXISTING_COUNT=$(aws ec2 describe-instances \
  --filters "Name=tag:Project,Values=microservices-lab" "Name=instance-state-name,Values=running,stopped,pending" \
  --query 'length(Reservations[].Instances[])' --output text)

if [ "$EXISTING_COUNT" -eq 0 ]; then
  AMI_ID=$(aws ec2 describe-images --owners amazon --query 'Images[0].ImageId' --output text)
  [ "$AMI_ID" == "None" ] && AMI_ID="ami-12345678"

  aws ec2 run-instances --image-id "$AMI_ID" --count 2 --instance-type t3.large \
    --tag-specifications 'ResourceType=instance,Tags=[{Key=Project,Value=microservices-lab},{Key=Environment,Value=Production},{Key=Role,Value=eks-worker}]' >/dev/null

  aws ec2 run-instances --image-id "$AMI_ID" --count 1 --instance-type t3.small \
    --tag-specifications 'ResourceType=instance,Tags=[{Key=Project,Value=microservices-lab},{Key=Environment,Value=Production},{Key=Role,Value=bastion}]' >/dev/null

  STOPPED_ID=$(aws ec2 run-instances --image-id "$AMI_ID" --count 1 --instance-type t3.micro \
    --tag-specifications 'ResourceType=instance,Tags=[{Key=Project,Value=microservices-lab},{Key=Environment,Value=Staging},{Key=Role,Value=load-generator}]' \
    --query 'Instances[0].InstanceId' --output text)

  aws ec2 stop-instances --instance-ids "$STOPPED_ID" >/dev/null
  echo "[INFO] Provisioned 4 tagged EC2 instances (3 running, 1 stopped)."
else
  echo "[INFO] Found $EXISTING_COUNT existing microservices-lab EC2 instances. Skipping creation."
fi

echo "[SUCCESS] Sandbox ready for cloud-store-platform!"