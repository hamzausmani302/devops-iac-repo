# locals{
#     kubernetes_version = var.cluster_version # Specify the EKS version you want to use
#     vpc_id = var.vpc_id
#     subnets = var.cluster_subnets
#     managed_node_groups = var.managed_node_groups
#     cluster_name = var.cluster_name
#     public_access = var.allow_public_access
# }



# resource "aws_eks_cluster" "my-example-eks-cluster" {
#   name = local.cluster_name

#   role_arn = aws_iam_role.cluster.arn
#   version  = local.kubernetes_version

#   vpc_config {
#     vpc_id = local.vpc_id
#     subnet_ids = [for subnet in local.subnets : subnet.id]
#     endpoint_public_access = local.public_access
    
#   }

#   depends_on = [
#     aws_iam_role.cluster
#   ]
# }

# resource "aws_iam_role" "cluster" {
#   name = "eks-cluster-example"
#   assume_role_policy = jsonencode({
#     Version = "2012-10-17"
#     Statement = [
#       {
#         Action = [
#           "sts:AssumeRole",
#           "sts:TagSession"
#         ]
#         Effect = "Allow"
#         Principal = {
#           Service = "eks.amazonaws.com"
#         }
#       },
#     ]
#   })
#   depends_on = [ 
#     aws_iam_role_policy_attachment.cluster_AmazonEKSClusterPolicy
#    ]
# }

# resource "aws_iam_role_policy_attachment" "cluster_AmazonEKSClusterPolicy" {
#   policy_arn = "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
#   role       = aws_iam_role.cluster.name
# }

