variable "region" {
  type        = string
  description = "AWS region to deploy into"
  default     = "us-east-1"
}

variable "environment" {
  type        = string
  description = "Environment/client identifier, applied as the Environment tag"
}

variable "vpc_name" {
  type        = string
  description = "Name of the VPC"
}

variable "vpc_cidr_block" {
  type        = string
  description = "CIDR block for the VPC"
  default     = "10.0.0.0/16"
}

variable "subnets" {
  type = list(object({
    subnet_name        = optional(string)
    availability_zone  = optional(string)
    cidr_block         = string
    public             = bool
    tags               = optional(map(string), {})
  }))
  description = "Subnets to create. availability_zone is auto-assigned round-robin across available AZs when omitted. public=true enables internet access via IGW and gets the ELB subnet tag; public=false routes via NAT and gets the EKS cluster subnet tag."
  default = [
    {
      cidr_block = "10.0.0.0/24"
      public     = true
    },
    {
      cidr_block = "10.0.1.0/24"
      public     = false
    }
  ]
}

variable "cluster_name" {
  type        = string
  description = "Name of the EKS cluster"
  default     = "my-eks-cluster"
}

variable "cluster_version" {
  type        = string
  description = "Kubernetes version for the EKS cluster"
  default     = "1.33"
}

variable "allow_public_access" {
  type        = bool
  description = "Whether the EKS cluster API endpoint is publicly accessible"
  default     = true
}

variable "managed_node_groups" {
  type = map(object({
    name             = string
    desired_capacity = number
    max_size         = number
    min_size         = number
    instance_type    = string
    tags             = map(string)
  }))
  description = "Managed node groups for the EKS cluster. Environment tag is merged in automatically."
  default = {
    "small" = {
      name             = "small-node-group"
      desired_capacity = 2
      max_size         = 2
      min_size         = 1
      instance_type    = "t2.small"
      tags             = {}
    }
  }
}

variable "tags" {
  type        = map(string)
  description = "Extra tags merged into the Environment tag for the VPC and node groups"
  default     = {}
}
