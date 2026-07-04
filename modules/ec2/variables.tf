variable "instance_name" {
  type = string
}
variable "instance_desc" {
  type = string
}
variable "instance_ami" {
    type = string
}
variable "instance_size" {
  type = string
  default = "t2.micro"
}
variable "vpc_id" {
    type = string
    nullable = true
}
variable "subnet_id" {
    type = string
    nullable = true
}
variable "ingress_rules" {
    type = list(object(
        {
            from_port = number
            to_port = number
            protocol = string
            cidr_block = optional(string)
        }
    ))
    default = []
}

variable "egress_rules" {
  type = list(object(
        {
            from_port = number
            to_port = number
            protocol = string
            cidr_block = optional(string)
        }
    ))
    default = []
}
variable "instance_tags" {
    type = map(string)
}
variable "security_groups_ids" {
  type = list(string)
  default = []
}
variable "allow_public_ip" {
  type = bool
  default = false
}
variable "key_pair" {
  type = string
  default = null
  nullable = true  
}

variable "user_data_file" {
  type = string
}
