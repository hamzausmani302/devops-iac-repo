

locals {
    instance_name = var.instance_name
    description = var.instance_desc
    vpc_id = var.vpc_id
    subnet_id = var.subnet_id
    security_groups = var.security_groups_ids
    tags = var.instance_tags
    egress_rules = var.egress_rules
    ingress_rules = var.ingress_rules
    ami = var.instance_ami
    size = var.instance_size
    allow_public_access = var.allow_public_ip
    key_pair = var.key_pair
    user_data_file = var.user_data_file
    security_group_count = length(local.security_groups) > 0 ? 1 : 0
}
# create a server with custom-script to run


resource "aws_security_group" "sg-group" {
    count =        local.security_group_count > 0 ? 0 : 1
    name        = local.instance_name
    description = local.description
    vpc_id      = local.vpc_id

    tags = local.tags
    # dynamic "egress" {
    #     for_each =toset(local.egress_rules)

    #     content {
    #       from_port = each.value.from_port
    #       to_port = each.value.to_port
    #       protocol = each.value.protocol
    #       cidr_blocks = each.value.cidr_blocks
    #     }
    # }
    # dynamic "ingress" {
    #     for_each ={
    #         for index, rule in local.ingress_rules: index => rule
    #     }
    #     content {
    #       from_port = each.value.from_port
    #       to_port = each.value.to_port
    #       protocol = each.value.protocol
    #       cidr_blocks = each.value.cidr_blocks
    #     }
    # }
    
}

resource "aws_vpc_security_group_egress_rule" "egress_rules" {
  for_each = {
    for index, rule in local.egress_rules: index => rule
  }
  security_group_id = aws_security_group.sg-group[0].id
  ip_protocol = each.value.protocol
  from_port = each.value.from_port
  to_port = each.value.to_port
  cidr_ipv4 = each.value.cidr_block
  depends_on = [ aws_security_group.sg-group ]
}

resource "aws_vpc_security_group_ingress_rule" "ingress_rules" {

  for_each = {
    for index, rule in local.ingress_rules: index => rule
  }
  security_group_id = aws_security_group.sg-group[0].id
  ip_protocol = each.value.protocol
  from_port = each.value.from_port
  to_port = each.value.to_port
  cidr_ipv4 = each.value.cidr_block
  
  depends_on = [ aws_security_group.sg-group ]
}


resource "aws_instance" "ec2_instance" {
  ami           = local.ami
  instance_type = "t2.micro"
  subnet_id = local.subnet_id
  security_groups = length(local.security_groups) > 0 ? local.security_groups : (
  length(aws_security_group.sg-group) > 0 ? [aws_security_group.sg-group[0].id] : []
  )
  associate_public_ip_address = local.allow_public_access
  tags = local.tags
  key_name = local.key_pair
  user_data = file(local.user_data_file)
  
}