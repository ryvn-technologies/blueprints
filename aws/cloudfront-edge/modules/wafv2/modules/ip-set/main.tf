resource "aws_wafv2_ip_set" "this" {
  name               = var.name
  description        = var.description
  scope              = var.scope
  region             = var.region
  ip_address_version = var.ip_address_version
  addresses          = var.addresses
  tags               = var.tags

  # Not in upstream. A web ACL rule that uses this IP set must stop using it
  # before AWS allows the delete. Without this, Terraform deletes the IP set
  # before it updates the web ACL.
  lifecycle {
    create_before_destroy = true
  }
}
