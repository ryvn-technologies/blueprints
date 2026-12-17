locals {
  azs = coalesce(var.zones, module.regions.regions_by_name[var.location].zones)
}

module "regions" {
  source                   = "git::https://github.com/Azure/terraform-azurerm-regions.git?ref=v0.8.2"
  recommended_regions_only = false
}
