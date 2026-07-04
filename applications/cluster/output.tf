output "eks_url" {
  value       = module.eks.cluster_endpoint
  description = "The endpoint URL of the EKS cluster"
}

output "vpc_id" {
  value       = module.vpc.vpc_id
  description = "The ID of the VPC"
}
