locals {
  nat_gateway_count  = var.use_nat_instance ? 0 : (var.single_nat_gateway ? 1 : length(var.availability_zones))
  private_rt_count   = var.use_nat_instance ? 1 : local.nat_gateway_count
  interface_services = var.enable_interface_endpoints ? toset(["ecr.api", "ecr.dkr", "sts", "ssm"]) : toset([])
}

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "${var.name}-vpc"
  }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id

  tags = {
    Name = "${var.name}-igw"
  }
}

# -----------------------------------------------------------------------------
# Public Subnets (NLB / NAT) — /20 blocks starting at offset 0
# -----------------------------------------------------------------------------
resource "aws_subnet" "public" {
  for_each = toset(var.availability_zones)

  vpc_id                  = aws_vpc.this.id
  cidr_block              = cidrsubnet(var.vpc_cidr, 4, index(var.availability_zones, each.key))
  availability_zone       = each.key
  map_public_ip_on_launch = true

  tags = {
    Name                                        = "${var.name}-public-${each.key}"
    "kubernetes.io/role/elb"                    = "1"
    "kubernetes.io/cluster/${var.cluster_name}" = "shared"
  }
}

# -----------------------------------------------------------------------------
# Private EKS Subnets — /20 blocks starting at offset 8 (4,091 usable IPs each)
# -----------------------------------------------------------------------------
resource "aws_subnet" "private" {
  for_each = toset(var.availability_zones)

  vpc_id            = aws_vpc.this.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 4, index(var.availability_zones, each.key) + 8)
  availability_zone = each.key

  tags = {
    Name                                        = "${var.name}-private-${each.key}"
    "kubernetes.io/role/internal-elb"           = "1"
    "kubernetes.io/cluster/${var.cluster_name}" = "shared"
  }
}

# -----------------------------------------------------------------------------
# Optional Isolated DB Subnets ($0 scaffold) — /24 blocks inside unused /20 #14
# Route table has local VPC route ONLY (no 0.0.0.0/0 egress).
# -----------------------------------------------------------------------------
resource "aws_subnet" "isolated_db" {
  for_each = var.create_isolated_db_subnets ? toset(var.availability_zones) : toset([])

  vpc_id            = aws_vpc.this.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, index(var.availability_zones, each.key) + 224)
  availability_zone = each.key

  tags = {
    Name = "${var.name}-isolated-db-${each.key}"
    Tier = "isolated-db"
  }
}

resource "aws_route_table" "isolated_db" {
  count  = var.create_isolated_db_subnets ? 1 : 0
  vpc_id = aws_vpc.this.id

  tags = {
    Name = "${var.name}-isolated-db-rt"
  }
}

resource "aws_route_table_association" "isolated_db" {
  for_each = var.create_isolated_db_subnets ? toset(var.availability_zones) : toset([])

  subnet_id      = aws_subnet.isolated_db[each.key].id
  route_table_id = aws_route_table.isolated_db[0].id
}

# -----------------------------------------------------------------------------
# Managed NAT Gateway(s) — active when use_nat_instance = false
# -----------------------------------------------------------------------------
resource "aws_eip" "nat" {
  count  = local.nat_gateway_count
  domain = "vpc"

  tags = {
    Name = "${var.name}-nat-eip-${count.index + 1}"
  }

  depends_on = [aws_internet_gateway.this]
}

resource "aws_nat_gateway" "this" {
  count = local.nat_gateway_count

  allocation_id = aws_eip.nat[count.index].id
  subnet_id     = aws_subnet.public[var.availability_zones[count.index]].id

  tags = {
    Name = "${var.name}-nat-${count.index + 1}"
  }

  depends_on = [aws_internet_gateway.this]
}

# -----------------------------------------------------------------------------
# Optional Spot NAT Instance (t4g.nano ARM64) — active when use_nat_instance = true
# Replaces managed NAT GW (~$0.048/hr) with a single Spot instance (~$0.002/hr).
# -----------------------------------------------------------------------------
data "aws_ami" "al2023_arm64" {
  count = var.use_nat_instance ? 1 : 0

  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-kernel-*-arm64"]
  }

  filter {
    name   = "architecture"
    values = ["arm64"]
  }

  filter {
    name   = "state"
    values = ["available"]
  }
}

resource "aws_security_group" "nat_instance" {
  count = var.use_nat_instance ? 1 : 0

  name        = "${var.name}-nat-instance-sg"
  description = "Allow VPC CIDR traffic into the Spot NAT instance for outbound masquerading"
  vpc_id      = aws_vpc.this.id

  ingress {
    description = "Inbound forwarding from private subnets (VPC CIDR only)"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = [var.vpc_cidr]
  }

  # Outbound NAT forwarding requires 0.0.0.0/0 egress to reach external registries/repos.
  egress {
    description = "Outbound NAT forwarding to internet"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.name}-nat-instance-sg"
  }
}

resource "aws_instance" "nat" {
  count = var.use_nat_instance ? 1 : 0

  ami                         = data.aws_ami.al2023_arm64[0].id
  instance_type               = var.nat_instance_type
  subnet_id                   = aws_subnet.public[var.availability_zones[0]].id
  vpc_security_group_ids      = [aws_security_group.nat_instance[0].id]
  associate_public_ip_address = true
  source_dest_check           = false

  # If Spot interrupts during a long lab session, private outbound traffic stops until you re-run terraform apply (or set nat_instance_spot = false for On-Demand stability).
  dynamic "instance_market_options" {
    for_each = var.nat_instance_spot ? [1] : []
    content {
      market_type = "spot"
      spot_options {
        spot_instance_type = "one-time"
      }
    }
  }

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  user_data = <<-EOF
    #!/usr/bin/env bash
    set -euo pipefail
    dnf install -y iptables-services
    sysctl -w net.ipv4.ip_forward=1
    echo "net.ipv4.ip_forward = 1" > /etc/sysctl.d/99-nat.conf
    PRIMARY_IF=$(ip route show default | awk '{print $5; exit}')
    iptables -t nat -A POSTROUTING -s ${var.vpc_cidr} -o "$PRIMARY_IF" -j MASQUERADE
    iptables -A FORWARD -s ${var.vpc_cidr} -j ACCEPT
    iptables -A FORWARD -m state --state RELATED,ESTABLISHED -j ACCEPT
    service iptables save
    systemctl enable iptables
  EOF

  tags = {
    Name = "${var.name}-nat-instance"
    Role = "nat-instance"
  }

  depends_on = [aws_internet_gateway.this]
}

# -----------------------------------------------------------------------------
# Route Tables
# -----------------------------------------------------------------------------
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }

  tags = {
    Name = "${var.name}-public-rt"
  }
}

resource "aws_route_table_association" "public" {
  for_each = toset(var.availability_zones)

  subnet_id      = aws_subnet.public[each.key].id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table" "private" {
  count  = local.private_rt_count
  vpc_id = aws_vpc.this.id

  dynamic "route" {
    for_each = var.use_nat_instance ? [] : [1]
    content {
      cidr_block     = "0.0.0.0/0"
      nat_gateway_id = aws_nat_gateway.this[count.index].id
    }
  }

  dynamic "route" {
    for_each = var.use_nat_instance ? [1] : []
    content {
      cidr_block           = "0.0.0.0/0"
      network_interface_id = aws_instance.nat[0].primary_network_interface_id
    }
  }

  tags = {
    Name = "${var.name}-private-rt-${count.index + 1}"
  }
}

resource "aws_route_table_association" "private" {
  for_each = toset(var.availability_zones)

  subnet_id      = aws_subnet.private[each.key].id
  route_table_id = (var.single_nat_gateway || var.use_nat_instance) ? aws_route_table.private[0].id : aws_route_table.private[index(var.availability_zones, each.key)].id
}

# -----------------------------------------------------------------------------
# Free S3 Gateway VPC Endpoint (ECR image layer pulls bypass NAT fees)
# -----------------------------------------------------------------------------
resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.${var.aws_region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = concat([aws_route_table.public.id], aws_route_table.private[*].id)

  tags = {
    Name = "${var.name}-s3-endpoint"
  }
}

# -----------------------------------------------------------------------------
# Optional Paid Interface VPC Endpoints (false in lab, true in prod)
# -----------------------------------------------------------------------------
resource "aws_security_group" "interface_endpoints" {
  count = var.enable_interface_endpoints ? 1 : 0

  name        = "${var.name}-vpce-sg"
  description = "Allow HTTPS from VPC CIDR to Interface VPC Endpoints"
  vpc_id      = aws_vpc.this.id

  ingress {
    description = "HTTPS from VPC"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  tags = {
    Name = "${var.name}-vpce-sg"
  }
}

resource "aws_vpc_endpoint" "interface" {
  for_each = local.interface_services

  vpc_id              = aws_vpc.this.id
  service_name        = "com.amazonaws.${var.aws_region}.${each.key}"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = [for az in var.availability_zones : aws_subnet.private[az].id]
  security_group_ids  = [aws_security_group.interface_endpoints[0].id]
  private_dns_enabled = true

  tags = {
    Name = "${var.name}-vpce-${replace(each.key, ".", "-")}"
  }
}

# -----------------------------------------------------------------------------
# Optional VPC Flow Logs (false in lab to avoid CloudWatch ingestion fees)
# -----------------------------------------------------------------------------
resource "aws_cloudwatch_log_group" "flow_logs" {
  count = var.enable_vpc_flow_logs ? 1 : 0

  name              = "/aws/vpc/${var.name}/flow-logs"
  retention_in_days = var.vpc_flow_log_retention_days
}

data "aws_iam_policy_document" "flow_logs_assume_role" {
  count = var.enable_vpc_flow_logs ? 1 : 0

  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["vpc-flow-logs.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "flow_logs" {
  count = var.enable_vpc_flow_logs ? 1 : 0

  name               = "${var.name}-vpc-flow-logs-role"
  assume_role_policy = data.aws_iam_policy_document.flow_logs_assume_role[0].json
}

data "aws_iam_policy_document" "flow_logs_write" {
  count = var.enable_vpc_flow_logs ? 1 : 0

  statement {
    effect = "Allow"
    actions = [
      "logs:CreateLogStream",
      "logs:PutLogEvents",
      "logs:DescribeLogGroups",
      "logs:DescribeLogStreams",
    ]
    resources = ["${aws_cloudwatch_log_group.flow_logs[0].arn}:*"]
  }
}

resource "aws_iam_role_policy" "flow_logs" {
  count = var.enable_vpc_flow_logs ? 1 : 0

  name   = "${var.name}-vpc-flow-logs-policy"
  role   = aws_iam_role.flow_logs[0].id
  policy = data.aws_iam_policy_document.flow_logs_write[0].json
}

resource "aws_flow_log" "this" {
  count = var.enable_vpc_flow_logs ? 1 : 0

  vpc_id               = aws_vpc.this.id
  traffic_type         = "ALL"
  log_destination_type = "cloud-watch-logs"
  log_destination      = aws_cloudwatch_log_group.flow_logs[0].arn
  iam_role_arn         = aws_iam_role.flow_logs[0].arn
}
