data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  common_tags = merge({ Environment = var.environment }, var.tags)
  azs         = data.aws_availability_zones.available.names

  vpc_subnets = [
    for idx, s in var.subnets : {
      subnet_name            = try(s.subnet_name, null)
      availability_zone      = coalesce(s.availability_zone, local.azs[idx % length(local.azs)])
      cidr_block             = s.cidr_block
      allow_public_ip        = s.public
      enable_internet_access = s.public
      tags = merge(
        s.tags,
        s.public ? { "kubernetes.io/role/elb" = "1" } : { "kubernetes.io/cluster/${var.cluster_name}" = "shared" }
      )
    }
  ]

  node_groups = {
    for k, g in var.managed_node_groups : k => merge(g, {
      tags = merge(g.tags, { Environment = var.environment })
    })
  }
}

module "vpc" {
  source = "../../modules/vpc"

  vpc_name       = var.vpc_name
  vpc_tags       = local.common_tags
  vpc_cidr_block = var.vpc_cidr_block
  vpc_subnets    = local.vpc_subnets
}

module "eks" {
  source = "../../modules/eks"

  vpc_id               = module.vpc.vpc_id
  cluster_subnets      = values(module.vpc.subnets)
  cluster_name         = var.cluster_name
  cluster_version      = var.cluster_version
  allow_public_access  = var.allow_public_access
  managed_node_groups  = local.node_groups
}
