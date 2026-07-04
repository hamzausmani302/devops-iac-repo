variable "vpc_name"{
    type=string
    description = "the name of VPC"
} 
variable "vpc_cidr_block" {
  type=string
  description = "CIDR block range"
  default = "10.0.0.0/16"
  validation {
    condition = length(regex("^\\d+\\.\\d+\\.\\d+\\.\\d+\\/\\d+$", var.vpc_cidr_block)) > 0 ? true: false
    error_message = "The cidr block is wrong"
  }
}
variable "vpc_tags" {
  type=map(string)
  description = "tag to assign to VPC and child resources"
}

variable "vpc_subnets" {
  type=list(
    object({
      subnet_name = optional(string)
      availability_zone = string
      cidr_block = string
      allow_public_ip = bool
      enable_internet_access = bool
      tags = optional(map(string), {})
    })
  )
}

variable "internet_gateway_id" {
  type=string
  default = null
  nullable = true
}

variable "nat_gateway_id" {
  type=string
  default = null
  nullable = true
}
