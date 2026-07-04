output "arn" {
  value = aws_vpc.vpc.arn
  depends_on = [ aws_vpc.vpc ]
}

output "owner_id" {
    value = aws_vpc.vpc.owner_id
    depends_on = [ aws_vpc.vpc ]
}

output "vpc_id" {
 value = aws_vpc.vpc.id 
}

output "subnets" {
  value = {
    for index, subnet in aws_subnet.subnet: index => subnet
  }
}