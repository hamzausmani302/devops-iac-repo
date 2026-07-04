locals{
    create_zone = var.create_zone
    fqdn = var.fqdn_name
    zone_id = var.zone_id
    public_ip = var.public_ip
}
resource "aws_route53_zone" "primary" {
  count = local.create_zone ? 1 : 0
  name = "${local.fqdn}"
}
resource "aws_route53_record" "www" {
    zone_id =  local.zone_id == null ? aws_route53_zone.primary[0].zone_id : local.zone_id
    name    = "www.${local.fqdn}"
    type    = "A"
    ttl     = 300
    records = [local.public_ip]
}