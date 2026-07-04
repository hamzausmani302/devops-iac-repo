variable "vpc_id" {
    type = string
    description = "The ID of the VPC where the EKS cluster will be created."
}

variable "cluster_subnets" {
  type = list(object({
    id = string
  }))
  description = "The IDs of the subnets where the EKS cluster will be created."
}


variable "allow_public_access" {
  type = bool
  description = "Whether to allow public access to the EKS cluster."
}

variable "cluster_version" {
  type = string
  description = "The Kubernetes version for the EKS cluster."
  default = "1.31"
}


variable "cluster_name" {
  type = string
  description = "The name of the EKS cluster."
}
variable "tags" {
  type = map(string)
  description = "A map of tags to assign to the EKS cluster and its resources."
  default = {}
}
variable "managed_node_groups" {
  type = map(object({
    name = string
    desired_capacity = number
    max_size = number
    min_size = number
    instance_type = string
    tags = map(string)
  }))
    description = "A map of managed node groups to create in the EKS cluster."
    default = {
      "small" = {
        name = "small-node-group"
        desired_capacity = 1
        max_size = 1
        min_size = 1
        instance_type = "t2.micro"
        tags = {"type" = "small"}
      }
}
}

variable "role_arn" {
  type = string
  description = "The ARN of the IAM role to associate with the EKS cluster."
  nullable = true
  default = null
}

