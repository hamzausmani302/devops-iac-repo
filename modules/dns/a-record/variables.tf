variable "create_zone" {
  type = bool
  default = true
}
variable "zone_id" {
    type = string
    default = null
    nullable = true
}
variable "fqdn_name" {
    type = string
}

variable "public_ip" {
  type = string
}