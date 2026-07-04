locals{
    kubernetes_version = var.cluster_version # Specify the EKS version you want to use
    vpc_id = var.vpc_id
    subnets = var.cluster_subnets
    managed_node_groups = var.managed_node_groups
    cluster_name = var.cluster_name
    public_access = var.allow_public_access
    node_groups = var.managed_node_groups
}

resource "aws_iam_role" "ec2_role" {
  name = "managed-node-role"

  # Terraform's "jsonencode" function converts a
  # Terraform expression result to valid JSON syntax.
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Sid    = ""
        Principal = {
          Service = "ec2.amazonaws.com"
        }
      },
    ]
  })
}

# 1. AmazonEKSWorkerNodePolicy
resource "aws_iam_role_policy_attachment" "worker_node_policy" {
  role       = aws_iam_role.ec2_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy"
}

# 2. AmazonEKS_CNI_Policy (required for VPC CNI)
resource "aws_iam_role_policy_attachment" "cni_policy" {
  role       = aws_iam_role.ec2_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy"
}

# 3. AmazonEC2ContainerRegistryReadOnly (pull images)
resource "aws_iam_role_policy_attachment" "ecr_readonly" {
  role       = aws_iam_role.ec2_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
}

module "eks" {
    source  = "terraform-aws-modules/eks/aws"
    version = "20.37.1"
    cluster_name = local.cluster_name
    cluster_version = local.kubernetes_version
    vpc_id = local.vpc_id
    subnet_ids = local.subnets[*].id
    cluster_endpoint_public_access = local.public_access
    enable_cluster_creator_admin_permissions = true
    create_cloudwatch_log_group= false
    create_iam_role = true
    cluster_addons = {
        coredns = {
            most_recent = true
            resolve_conflicts_on_create = "OVERWRITE"
            configuration_values = jsonencode({"replicaCount": 1})
        }

        vpc-cni = {
            most_recent = true
            service_account_role_arn = aws_iam_role.vpc_cni.arn
        }

        kube-proxy = {
            most_recent = true
        }
    
    }
    eks_managed_node_groups = {
        for name, group in local.node_groups : name => {
            name = group.name
            desired_capacity = group.desired_capacity
            max_size = group.max_size
            min_size = group.min_size
            instance_types = [group.instance_type]
            tags = merge(group.tags, {"type" = name})
            iam_role_arn = aws_iam_role.ec2_role.arn
            create_iam_role= false
        }
    }
    access_entries = {
        
        root = {
            principal_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
            policy_associations = {
                eks-full-access = {
                    policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
                    access_scope = {
                        type = "cluster"
                    }
                }
            }    
        },
        node_access_entry = {
            principal_arn = aws_iam_role.ec2_role.arn
            policy_associations = {
                eks-full-access = {
                    policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
                    access_scope = {
                        type = "cluster"
                    }
                }
            }    
        }
    }
}   



resource "aws_iam_role" "vpc_cni" {
  name               = "local-vpc-cni"
  assume_role_policy = <<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {
        "Federated": "${module.eks.oidc_provider_arn}"
      },
      "Action": "sts:AssumeRoleWithWebIdentity",
      "Condition": {
        "StringEquals": {
          "${module.eks.oidc_provider}:sub": "system:serviceaccount:kube-system:aws-node"
        }
      }
    }
  ]
}
EOF
}
resource "aws_iam_role_policy_attachment" "vpc_cni" {
  role       = aws_iam_role.vpc_cni.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy"

}
