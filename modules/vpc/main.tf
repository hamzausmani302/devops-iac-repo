/*
VPC NAME
CIDR_BLOCK
SUBNETS
    SUBNET OPTIONS
*/
# Create a VPC

locals {
  subnets = var.vpc_subnets
  vpc_tags = var.vpc_tags
  vpc_cidr = var.vpc_cidr_block
  zones = data.aws_availability_zones.available.names
  internet_gateway_id = var.internet_gateway_id
  nat_gateway_id = var.nat_gateway_id
  public_subnet_ids = [
    for k, s in aws_subnet.subnet :
    s.id if lookup(local.subnets[k], "allow_public_ip", false)
  ]

}

check "availability_zones" {
  assert {
    condition = length(local.zones) > 0
    error_message = "No available zones to deploy in"
  }
}

resource "aws_vpc" "vpc"{
    cidr_block = local.vpc_cidr
    tags = local.vpc_tags
    enable_dns_hostnames = true
}

# Create subnets
resource "aws_subnet" "subnet" {
    for_each =  {
        for index, subnet in local.subnets : index => subnet
    }
    vpc_id = aws_vpc.vpc.id
    cidr_block = each.value.cidr_block
    availability_zone = lookup(each.value, "availability_zone", local.zones[0])
    map_public_ip_on_launch = lookup(each.value, "allow_public_ip", false )
    depends_on = [ aws_vpc.vpc ]
    tags = merge({
      Name =  lookup(each.value, "subnet_name",  format("%s-subnet-%s", aws_vpc.vpc.id , each.key) )  
    }, each.value.tags)
}

# Create internet gateway
resource "aws_internet_gateway" "gw" {
  count = local.internet_gateway_id == null ? 1 : 0
  vpc_id = aws_vpc.vpc.id
  tags = merge({
  },
  local.vpc_tags)
}
resource "aws_eip" "nat_eip" {
  
}
# create NAT gateway 
resource "aws_nat_gateway" "nat" {
  count = local.nat_gateway_id == null ? 1 : 0
  allocation_id = aws_eip.nat_eip.allocation_id
  
  subnet_id     = one(local.public_subnet_ids)
  tags = {
    Name = "nat-eks"
  }
  depends_on = [ aws_internet_gateway.gw[0] , aws_subnet.subnet]
  # To ensure proper ordering, it is recommended to add an explicit dependency
  # on the Internet Gateway for the VPC.
}

# Create route table for both the subnets to allow certain traffic
resource "aws_route_table" "route_tables" {
  for_each = {
    for index, subnet in local.subnets : index => subnet  
  }

  vpc_id = aws_vpc.vpc.id
  # if enabled then create the NAT block
  dynamic "route" {
    for_each = each.value.enable_internet_access ?tomap({}) :  tomap({1 = 1}) 
    content {
      cidr_block = "0.0.0.0/0"
      gateway_id = local.nat_gateway_id != null ? local.nat_gateway_id   : aws_nat_gateway.nat[0].id
    }
  }
  dynamic "route" {
    for_each = each.value.enable_internet_access ?  tomap({1 = 1}): tomap({}) 
    content {
      cidr_block = "0.0.0.0/0"
      gateway_id = local.internet_gateway_id != null ? local.internet_gateway_id   : aws_internet_gateway.gw[0].id
    }
  }
  
  tags = local.vpc_tags
  depends_on = [ aws_subnet.subnet ]
}
# add route for IGW
# resource "aws_route" "public_default_route" {
#   route_table_id         = aws_route_table.route_tables[0].id
#   destination_cidr_block = "0.0.0.0/0"
#   gateway_id             = local.internet_gateway_id != null ? local.internet_gateway_id  : aws_internet_gateway.gw[0].id
#   depends_on = [ aws_route_table.route_tables ]
# }

# Associate route tbale to the public subnet 
resource "aws_route_table_association" "a" {
  for_each = {
    for index, subnet in aws_subnet.subnet: index => subnet 
  }
  subnet_id      = aws_subnet.subnet[each.key].id
  route_table_id = aws_route_table.route_tables[each.key].id
  depends_on = [ aws_subnet.subnet ]
}

# Create a route for internet gateway