# Provisioning a Production-Ready EKS Cluster with Terraform for a GitOps Stack

When you're running a serious Kubernetes workload — one with Istio, ArgoCD, Argo Rollouts, cert-manager, and Prometheus all playing together — you can't afford to wing the cluster setup. You need repeatable, reviewable, auditable infrastructure. That's what Terraform gives you.

This article walks through the exact Terraform code we used to provision the EKS cluster that runs the **GenStore** production GitOps stack: a multi-service application with blue-green and canary deployments, Istio service mesh, automated TLS via cert-manager, and full observability via Prometheus and Grafana.

By the end, you'll have a working EKS cluster wired up for GitOps — ready for ArgoCD to take over and manage everything above the infrastructure layer.

---

## Architecture Overview

The full flow looks like this:

```
Terraform
  └── VPC (3 AZs, public + private subnets, NAT Gateway)
  └── EKS Cluster (managed control plane, KMS-encrypted etcd)
  └── Managed Node Group (t3.medium × 3)
  └── EKS Add-ons (vpc-cni, coredns, kube-proxy, ebs-csi-driver)
  └── IRSA (IAM Roles for Service Accounts)
       ├── ArgoCD → ECR pull
       └── cert-manager → Route 53 DNS-01
  └── ECR Repositories (Docker images + OCI Helm charts)

          ↓  terraform apply

EKS Cluster (ready)

          ↓  manual bootstrap (one-time)

ArgoCD → Argo Rollouts → Istio → cert-manager → GenStore App

          ↓  GitOps takes over

infra-repository (GitHub) drives all future changes
```

Once Terraform runs, a 10-step bootstrap sequence installs the platform tooling. After that, every change goes through Git — no more `kubectl apply` by hand.

---

## Prerequisites

**Tools**

- Terraform ≥ 1.6
- AWS CLI v2 (`aws --version`)
- `kubectl`
- Helm 3
- `aws-iam-authenticator` (or use the AWS CLI credential helper)

**AWS IAM permissions**

Your IAM user/role needs at minimum:

- `AmazonEKSClusterPolicy`
- `AmazonEC2FullAccess` (for VPC and node group resources)
- `IAMFullAccess` (for IRSA roles and OIDC provider)
- `AmazonECRFullAccess`
- `AmazonS3FullAccess` + `AmazonDynamoDBFullAccess` (for remote state backend)

**Remote state backend (create once before `terraform init`)**

```bash
# S3 bucket for state
aws s3api create-bucket \
  --bucket genstore-terraform-state \
  --region us-east-1

aws s3api put-bucket-versioning \
  --bucket genstore-terraform-state \
  --versioning-configuration Status=Enabled

aws s3api put-bucket-encryption \
  --bucket genstore-terraform-state \
  --server-side-encryption-configuration '{
    "Rules": [{"ApplyServerSideEncryptionByDefault": {"SSEAlgorithm": "AES256"}}]
  }'

# DynamoDB table for state locking
aws dynamodb create-table \
  --table-name genstore-terraform-locks \
  --attribute-definitions AttributeName=LockID,AttributeType=S \
  --key-schema AttributeName=LockID,KeyType=HASH \
  --billing-mode PAY_PER_REQUEST \
  --region us-east-1
```

---

## Repository Structure

```
iac/
├── main.tf               # Root module — calls vpc and eks modules
├── variables.tf          # All input variables
├── outputs.tf            # Cluster endpoint, OIDC issuer, ECR URLs
├── versions.tf           # Provider versions + S3 backend
├── terraform.tfvars.example  # Example values (safe to commit)
└── modules/
    ├── vpc/
    │   ├── main.tf       # VPC, subnets, NAT, IGW, route tables
    │   ├── variables.tf
    │   └── outputs.tf
    └── eks/
        ├── main.tf       # EKS cluster, node group, add-ons, IRSA, ECR
        ├── variables.tf
        └── outputs.tf
```

---

## `versions.tf`

```hcl
terraform {
  required_version = ">= 1.6"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.40"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
  }

  backend "s3" {
    bucket         = "genstore-terraform-state"
    key            = "prod/eks/terraform.tfstate"
    region         = "us-east-1"
    dynamodb_table = "genstore-terraform-locks"
    encrypt        = true
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project     = "genstore"
      Environment = var.environment
      ManagedBy   = "terraform"
    }
  }
}
```

---

## `variables.tf`

```hcl
variable "region" {
  description = "AWS region to deploy into"
  type        = string
  default     = "us-east-1"
}

variable "environment" {
  description = "Environment name (prod, staging)"
  type        = string
  default     = "prod"
}

variable "cluster_name" {
  description = "EKS cluster name"
  type        = string
  default     = "genstore-prod"
}

variable "k8s_version" {
  description = "Kubernetes version"
  type        = string
  default     = "1.31"
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "availability_zones" {
  description = "List of AZs for subnet distribution"
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b", "us-east-1c"]
}

variable "node_instance_type" {
  description = "EC2 instance type for managed node group"
  type        = string
  default     = "t3.medium"
}

variable "node_desired_size" {
  description = "Desired number of nodes"
  type        = number
  default     = 3
}

variable "node_min_size" {
  description = "Minimum number of nodes"
  type        = number
  default     = 2
}

variable "node_max_size" {
  description = "Maximum number of nodes"
  type        = number
  default     = 6
}

variable "ecr_service_names" {
  description = "List of ECR repositories to create (one per microservice)"
  type        = list(string)
  default = [
    "frontend-service",
    "auth-service",
    "catalog-service",
    "inference-service",
    "helm"  # OCI Helm chart repository
  ]
}
```

---

## `main.tf`

```hcl
module "vpc" {
  source = "./modules/vpc"

  cluster_name       = var.cluster_name
  vpc_cidr           = var.vpc_cidr
  availability_zones = var.availability_zones
}

module "eks" {
  source = "./modules/eks"

  cluster_name       = var.cluster_name
  k8s_version        = var.k8s_version
  vpc_id             = module.vpc.vpc_id
  private_subnet_ids = module.vpc.private_subnet_ids
  node_instance_type = var.node_instance_type
  node_desired_size  = var.node_desired_size
  node_min_size      = var.node_min_size
  node_max_size      = var.node_max_size
  ecr_service_names  = var.ecr_service_names
  region             = var.region
}
```

---

## `modules/vpc/main.tf`

```hcl
locals {
  # Carve the VPC CIDR into /20 blocks: first half private, second half public
  private_subnets = [for i, az in var.availability_zones : cidrsubnet(var.vpc_cidr, 4, i)]
  public_subnets  = [for i, az in var.availability_zones : cidrsubnet(var.vpc_cidr, 4, i + length(var.availability_zones))]
}

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "${var.cluster_name}-vpc"
    # Required for EKS to discover the VPC
    "kubernetes.io/cluster/${var.cluster_name}" = "shared"
  }
}

# ── Internet Gateway ───────────────────────────────────────────────────────────

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id

  tags = { Name = "${var.cluster_name}-igw" }
}

# ── Public Subnets ─────────────────────────────────────────────────────────────

resource "aws_subnet" "public" {
  count = length(var.availability_zones)

  vpc_id                  = aws_vpc.this.id
  cidr_block              = local.public_subnets[count.index]
  availability_zone       = var.availability_zones[count.index]
  map_public_ip_on_launch = true

  tags = {
    Name = "${var.cluster_name}-public-${var.availability_zones[count.index]}"
    # Required for AWS Load Balancer Controller to place internet-facing ALBs
    "kubernetes.io/role/elb"                            = "1"
    "kubernetes.io/cluster/${var.cluster_name}"         = "shared"
  }
}

# ── Private Subnets ────────────────────────────────────────────────────────────

resource "aws_subnet" "private" {
  count = length(var.availability_zones)

  vpc_id            = aws_vpc.this.id
  cidr_block        = local.private_subnets[count.index]
  availability_zone = var.availability_zones[count.index]

  tags = {
    Name = "${var.cluster_name}-private-${var.availability_zones[count.index]}"
    # Required for AWS Load Balancer Controller to place internal ALBs
    "kubernetes.io/role/internal-elb"                   = "1"
    "kubernetes.io/cluster/${var.cluster_name}"         = "shared"
    # Required for Karpenter node provisioning (if adopted later)
    "karpenter.sh/discovery"                            = var.cluster_name
  }
}

# ── NAT Gateway (single, in first public subnet) ───────────────────────────────

resource "aws_eip" "nat" {
  domain = "vpc"
  tags   = { Name = "${var.cluster_name}-nat-eip" }
}

resource "aws_nat_gateway" "this" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public[0].id

  tags = { Name = "${var.cluster_name}-nat" }

  depends_on = [aws_internet_gateway.this]
}

# ── Route Tables ───────────────────────────────────────────────────────────────

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }

  tags = { Name = "${var.cluster_name}-public-rt" }
}

resource "aws_route_table_association" "public" {
  count          = length(aws_subnet.public)
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table" "private" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.this.id
  }

  tags = { Name = "${var.cluster_name}-private-rt" }
}

resource "aws_route_table_association" "private" {
  count          = length(aws_subnet.private)
  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private.id
}
```

**`modules/vpc/variables.tf`**

```hcl
variable "cluster_name" { type = string }
variable "vpc_cidr"     { type = string }
variable "availability_zones" { type = list(string) }
```

**`modules/vpc/outputs.tf`**

```hcl
output "vpc_id"             { value = aws_vpc.this.id }
output "public_subnet_ids"  { value = aws_subnet.public[*].id }
output "private_subnet_ids" { value = aws_subnet.private[*].id }
```

---

## `modules/eks/main.tf`

This is the heart of the setup. We'll walk through it in logical sections.

### IAM — Cluster Role

```hcl
data "aws_iam_policy_document" "eks_assume_role" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["eks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "cluster" {
  name               = "${var.cluster_name}-cluster-role"
  assume_role_policy = data.aws_iam_policy_document.eks_assume_role.json
}

resource "aws_iam_role_policy_attachment" "cluster_policy" {
  role       = aws_iam_role.cluster.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
}
```

### KMS Key for etcd Encryption

```hcl
resource "aws_kms_key" "eks" {
  description             = "KMS key for EKS secrets encryption"
  deletion_window_in_days = 30
  enable_key_rotation     = true

  tags = { Name = "${var.cluster_name}-eks-kms" }
}

resource "aws_kms_alias" "eks" {
  name          = "alias/${var.cluster_name}-eks"
  target_key_id = aws_kms_key.eks.key_id
}
```

### EKS Cluster

```hcl
resource "aws_eks_cluster" "this" {
  name     = var.cluster_name
  version  = var.k8s_version
  role_arn = aws_iam_role.cluster.arn

  vpc_config {
    subnet_ids              = var.private_subnet_ids
    endpoint_private_access = true
    endpoint_public_access  = true  # Set to false after initial setup if desired
    public_access_cidrs     = ["0.0.0.0/0"]
  }

  encryption_config {
    resources = ["secrets"]
    provider {
      key_arn = aws_kms_key.eks.arn
    }
  }

  enabled_cluster_log_types = [
    "api",
    "audit",
    "authenticator",
    "controllerManager",
    "scheduler"
  ]

  depends_on = [aws_iam_role_policy_attachment.cluster_policy]
}
```

### IAM — Node Group Role

```hcl
data "aws_iam_policy_document" "nodes_assume_role" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "nodes" {
  name               = "${var.cluster_name}-node-role"
  assume_role_policy = data.aws_iam_policy_document.nodes_assume_role.json
}

resource "aws_iam_role_policy_attachment" "nodes_worker" {
  role       = aws_iam_role.nodes.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy"
}

resource "aws_iam_role_policy_attachment" "nodes_cni" {
  role       = aws_iam_role.nodes.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy"
}

resource "aws_iam_role_policy_attachment" "nodes_ecr" {
  role       = aws_iam_role.nodes.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
}
```

### Managed Node Group

```hcl
resource "aws_eks_node_group" "main" {
  cluster_name    = aws_eks_cluster.this.name
  node_group_name = "${var.cluster_name}-main"
  node_role_arn   = aws_iam_role.nodes.arn
  subnet_ids      = var.private_subnet_ids

  instance_types = [var.node_instance_type]

  scaling_config {
    desired_size = var.node_desired_size
    min_size     = var.node_min_size
    max_size     = var.node_max_size
  }

  update_config {
    max_unavailable = 1
  }

  labels = {
    role = "main"
  }

  depends_on = [
    aws_iam_role_policy_attachment.nodes_worker,
    aws_iam_role_policy_attachment.nodes_cni,
    aws_iam_role_policy_attachment.nodes_ecr,
  ]
}
```

### EKS Add-ons

```hcl
locals {
  addons = {
    vpc-cni            = {}
    kube-proxy         = {}
    coredns            = {}
    aws-ebs-csi-driver = {}
  }
}

resource "aws_eks_addon" "this" {
  for_each = local.addons

  cluster_name                = aws_eks_cluster.this.name
  addon_name                  = each.key
  resolve_conflicts_on_update = "OVERWRITE"

  depends_on = [aws_eks_node_group.main]
}
```

### OIDC Provider (required for IRSA)

```hcl
data "tls_certificate" "eks_oidc" {
  url = aws_eks_cluster.this.identity[0].oidc[0].issuer
}

resource "aws_iam_openid_connect_provider" "eks" {
  url             = aws_eks_cluster.this.identity[0].oidc[0].issuer
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = [data.tls_certificate.eks_oidc.certificates[0].sha1_fingerprint]
}
```

### IRSA — ArgoCD (ECR Pull)

ArgoCD needs to pull Helm charts from ECR OCI repositories without a static token.

```hcl
data "aws_caller_identity" "current" {}

data "aws_iam_policy_document" "argocd_ecr_assume" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    effect  = "Allow"

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.eks.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${replace(aws_iam_openid_connect_provider.eks.url, "https://", "")}:sub"
      values   = ["system:serviceaccount:argocd:argocd-application-controller"]
    }
  }
}

resource "aws_iam_role" "argocd_ecr" {
  name               = "${var.cluster_name}-argocd-ecr"
  assume_role_policy = data.aws_iam_policy_document.argocd_ecr_assume.json
}

resource "aws_iam_role_policy_attachment" "argocd_ecr" {
  role       = aws_iam_role.argocd_ecr.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
}
```

### IRSA — cert-manager (Route 53 DNS-01)

cert-manager needs to create/delete Route 53 TXT records for Let's Encrypt ACME DNS-01 challenges.

```hcl
data "aws_iam_policy_document" "certmanager_assume" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    effect  = "Allow"

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.eks.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${replace(aws_iam_openid_connect_provider.eks.url, "https://", "")}:sub"
      values   = ["system:serviceaccount:cert-manager:cert-manager"]
    }
  }
}

resource "aws_iam_role" "certmanager" {
  name               = "${var.cluster_name}-certmanager-route53"
  assume_role_policy = data.aws_iam_policy_document.certmanager_assume.json
}

data "aws_iam_policy_document" "certmanager_route53" {
  statement {
    actions   = ["route53:GetChange"]
    resources = ["arn:aws:route53:::change/*"]
  }

  statement {
    actions = [
      "route53:ChangeResourceRecordSets",
      "route53:ListResourceRecordSets"
    ]
    resources = ["arn:aws:route53:::hostedzone/*"]
  }

  statement {
    actions   = ["route53:ListHostedZonesByName"]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "certmanager_route53" {
  name   = "${var.cluster_name}-certmanager-route53"
  policy = data.aws_iam_policy_document.certmanager_route53.json
}

resource "aws_iam_role_policy_attachment" "certmanager_route53" {
  role       = aws_iam_role.certmanager.name
  policy_arn = aws_iam_policy.certmanager_route53.arn
}
```

### ECR Repositories

One repository per microservice and one OCI repository for Helm charts.

```hcl
resource "aws_ecr_repository" "services" {
  for_each = toset(var.ecr_service_names)

  name                 = each.value
  image_tag_mutability = "MUTABLE"

  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "KMS"
    kms_key         = aws_kms_key.eks.arn
  }

  tags = { Name = each.value }
}

resource "aws_ecr_lifecycle_policy" "services" {
  for_each   = aws_ecr_repository.services
  repository = each.value.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep last 10 images"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 10
      }
      action = { type = "expire" }
    }]
  })
}
```

**`modules/eks/variables.tf`**

```hcl
variable "cluster_name"       { type = string }
variable "k8s_version"        { type = string }
variable "vpc_id"             { type = string }
variable "private_subnet_ids" { type = list(string) }
variable "node_instance_type" { type = string }
variable "node_desired_size"  { type = number }
variable "node_min_size"      { type = number }
variable "node_max_size"      { type = number }
variable "ecr_service_names"  { type = list(string) }
variable "region"             { type = string }
```

---

## `outputs.tf`

```hcl
output "cluster_name" {
  description = "EKS cluster name"
  value       = module.eks.cluster_name
}

output "cluster_endpoint" {
  description = "EKS API server endpoint"
  value       = module.eks.cluster_endpoint
}

output "cluster_oidc_issuer_url" {
  description = "OIDC issuer URL — needed to configure IRSA annotations"
  value       = module.eks.oidc_issuer_url
}

output "vpc_id" {
  value = module.vpc.vpc_id
}

output "private_subnet_ids" {
  value = module.vpc.private_subnet_ids
}

output "ecr_registry_url" {
  description = "ECR registry base URL (prefix all image names with this)"
  value       = module.eks.ecr_registry_url
}

output "argocd_irsa_role_arn" {
  description = "IAM Role ARN to annotate the ArgoCD service account"
  value       = module.eks.argocd_irsa_role_arn
}

output "certmanager_irsa_role_arn" {
  description = "IAM Role ARN to annotate the cert-manager service account"
  value       = module.eks.certmanager_irsa_role_arn
}
```

**`modules/eks/outputs.tf`**

```hcl
output "cluster_name"             { value = aws_eks_cluster.this.name }
output "cluster_endpoint"         { value = aws_eks_cluster.this.endpoint }
output "oidc_issuer_url"          { value = aws_eks_cluster.this.identity[0].oidc[0].issuer }
output "ecr_registry_url"         { value = "${data.aws_caller_identity.current.account_id}.dkr.ecr.${var.region}.amazonaws.com" }
output "argocd_irsa_role_arn"     { value = aws_iam_role.argocd_ecr.arn }
output "certmanager_irsa_role_arn" { value = aws_iam_role.certmanager.arn }
```

---

## `terraform.tfvars.example`

```hcl
region             = "us-east-1"
environment        = "prod"
cluster_name       = "genstore-prod"
k8s_version        = "1.31"

vpc_cidr           = "10.0.0.0/16"
availability_zones = ["us-east-1a", "us-east-1b", "us-east-1c"]

node_instance_type = "t3.medium"
node_desired_size  = 3
node_min_size      = 2
node_max_size      = 6

ecr_service_names = [
  "frontend-service",
  "auth-service",
  "catalog-service",
  "inference-service",
  "helm"
]
```

Copy this to `terraform.tfvars` and fill in your values. **Never commit `terraform.tfvars`** — add it to `.gitignore`.

---

## Step-by-Step Deployment

**1. Clone and configure**

```bash
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars with your cluster name, region, etc.
```

**2. Initialize**

```bash
cd iac/
terraform init
```

This downloads the AWS provider and configures the S3 backend.

**3. Review the plan**

```bash
terraform plan -out=tfplan
```

Review every resource before applying. Pay special attention to the IAM roles and KMS key — these are hard to change later.

**4. Apply**

```bash
terraform apply tfplan
```

The full run takes approximately **12–15 minutes**. EKS control plane provisioning is the bottleneck.

**5. Configure kubectl**

```bash
aws eks update-kubeconfig \
  --name $(terraform output -raw cluster_name) \
  --region us-east-1
```

**6. Verify**

```bash
kubectl get nodes
# NAME                          STATUS   ROLES    AGE   VERSION
# ip-10-0-1-12.ec2.internal     Ready    <none>   2m    v1.31.x
# ip-10-0-2-45.ec2.internal     Ready    <none>   2m    v1.31.x
# ip-10-0-3-78.ec2.internal     Ready    <none>   2m    v1.31.x

kubectl get pods -A
# All system pods (coredns, kube-proxy, vpc-cni, ebs-csi) should be Running
```

---

## Post-Cluster Bootstrap

Terraform hands off at this point. The cluster is running — now the platform tooling goes in. This follows the 10-step sequence from `infra-repository/README.md`:

**1. Install ArgoCD**

```bash
kubectl create namespace argocd
kubectl apply -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
```

**2. Install Argo Rollouts**

```bash
kubectl create namespace argo-rollouts
kubectl apply -n argo-rollouts -f https://github.com/argoproj/argo-rollouts/releases/latest/download/install.yaml
```

**3. Install Istio CRDs, Istiod, and Ingress Gateway**

Use the ArgoCD App-of-Apps pattern (defined in `infra-repository/prod/k8s/gitops/`). Apply the Istio CRD app first, wait for sync, then apply Istiod and the gateway.

**4. Install cert-manager**

```bash
helm install cert-manager jetstack/cert-manager \
  --namespace cert-manager \
  --create-namespace \
  --version v1.16.0 \
  --set crds.enabled=true \
  --set serviceAccount.annotations."eks\.amazonaws\.com/role-arn"=$(terraform output -raw certmanager_irsa_role_arn)
```

The IRSA annotation lets cert-manager assume the Route 53 IAM role without storing any AWS credentials in the cluster.

**5. Apply ClusterIssuers and TLS certificate**

```bash
kubectl apply -f infra-repository/prod/k8s/additional-resources/clusterissuer.yaml
kubectl apply -f infra-repository/prod/k8s/additional-resources/certificate.yaml
```

**6. Configure ArgoCD to use IRSA for ECR**

Annotate the ArgoCD service account with the IRSA role output by Terraform:

```bash
kubectl annotate serviceaccount argocd-application-controller \
  -n argocd \
  eks.amazonaws.com/role-arn=$(terraform output -raw argocd_irsa_role_arn)
```

**7. Deploy the GenStore application**

Apply the ArgoCD Application manifest — ArgoCD will pull the Helm umbrella chart from ECR and sync everything into the cluster:

```bash
kubectl apply -f infra-repository/prod/k8s/gitops/projects/project.yaml
kubectl apply -f infra-repository/prod/k8s/gitops/applications/app.yaml
kubectl apply -f infra-repository/prod/k8s/gitops/applications/monitoring.yaml
```

From here, every change goes through Git. Merge to `main` in `infra-repository` and ArgoCD picks it up automatically.

---

## Security Best Practices

**Remote state only.** Never let `terraform.tfstate` live on a developer's laptop. The S3 backend with DynamoDB locking ensures one person applies at a time and state is always recoverable.

**Use IRSA everywhere.** Static AWS credentials in Kubernetes Secrets expire, get leaked, and create rotation headaches. IRSA binds IAM permissions to specific service accounts using short-lived tokens — no secret management overhead.

**Rotate the GitHub PAT.** If you're using `infra-repository/prod/k8s/gitops/repositories/source.yaml`, the GitHub Personal Access Token in that file should be stored in AWS Secrets Manager and synced via External Secrets Operator — not committed in plaintext.

**KMS-encrypted etcd.** The `encryption_config` block in the EKS cluster resource ensures that all Kubernetes Secrets (including ArgoCD's Git credentials) are encrypted at rest. The KMS key has automatic rotation enabled.

**Private node subnets.** Worker nodes live in private subnets with no public IPs. All inbound traffic goes through the Istio Ingress Gateway, which is the only resource in a public subnet (via a Network Load Balancer).

**ECR image scanning.** All ECR repositories have `scan_on_push = true`. Hook this into your CI pipeline to fail builds on critical CVEs before images reach the cluster.

---

## Troubleshooting

**Nodes stuck in `NotReady`**

Nine times out of ten this is a missing IAM policy on the node role. Verify all three attachments are present: `AmazonEKSWorkerNodePolicy`, `AmazonEKS_CNI_Policy`, `AmazonEC2ContainerRegistryReadOnly`. You can check with:

```bash
aws iam list-attached-role-policies \
  --role-name genstore-prod-node-role
```

**IRSA not working (403 from ECR or Route 53)**

Check that the OIDC provider ARN in the assume-role policy matches the cluster's issuer URL exactly. The `replace()` call in the trust policy strips `https://` — verify the subject condition value matches what's actually in the token:

```bash
kubectl exec -n argocd deploy/argocd-application-controller -- \
  cat /var/run/secrets/eks.amazonaws.com/serviceaccount/token | \
  cut -d. -f2 | base64 -d | python3 -m json.tool | grep sub
```

**ECR token expired (ArgoCD Helm pull fails)**

ECR tokens are valid for 12 hours. The IRSA setup above avoids this for ArgoCD's controller, but if you're using a static `ecr-helm-repo` secret in ArgoCD, set up a refresh CronJob:

```bash
kubectl create cronjob ecr-token-refresh \
  --image=amazon/aws-cli \
  --schedule="0 */11 * * *" \
  --namespace argocd \
  -- sh -c 'TOKEN=$(aws ecr get-login-password --region us-east-1); \
    kubectl patch secret ecr-helm-repo \
      -n argocd \
      -p "{\"stringData\":{\"password\":\"$TOKEN\"}}"'
```

**`terraform apply` fails on EKS cluster with `InvalidParameterException`**

Usually means the IAM role doesn't yet have propagated permissions. Terraform handles this with `depends_on`, but AWS IAM propagation can occasionally lag. Re-run `terraform apply` — it's idempotent.

---

## What's Next

With the cluster running and the GenStore stack deployed via GitOps, the natural next steps from the project roadmap are:

- **Karpenter** — replace the Cluster Autoscaler with Karpenter for faster, more cost-efficient node provisioning
- **HashiCorp Vault** — centralized secrets management to replace Kubernetes Secrets for database credentials and API keys
- **Kiali** — service mesh observability on top of Istio for visual traffic topology
- **Load testing** — establish baseline throughput and breaking points using k6 or Locust before enabling autoscaling triggers
- **SRE observability** — distributed tracing with Tempo or Jaeger to complement the existing Prometheus + Grafana setup

---

*The full source for this project — including the GitOps manifests, Helm charts, and CI scripts — lives in the `full-devops-project` repository.*
