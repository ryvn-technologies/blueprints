locals {
  # Reserve the first /28 of infrastructure slot 6. Compact VNets have only four slots.
  # See https://learn.microsoft.com/en-us/azure/aks/api-server-vnet-integration#availability
  # AKS refuses the integration in an encrypted VNet for v4 and later VM sizes, the module's
  # defaults among them (VNetEncryptionNotCompatibleWithAPIServerVNetIntegration).
  # See https://learn.microsoft.com/en-us/azure/aks/api-server-vnet-integration#limitations
  existing_vnet_encrypted               = try(data.azapi_resource.existing_vnet[0].output.properties.encryption.enabled, false) == true
  api_server_vnet_integration_supported = local.infrastructure_subnet_newbits >= 3 && var.location != "qatarcentral" && !local.existing_vnet_encrypted

  # A new cluster starts with the integration. An existing cluster converts only on
  # request, because the conversion reimages every node. A cluster that has the
  # integration keeps it, because removing the API server subnet replaces the cluster.
  api_server_vnet_integration_active = try(data.azapi_resource.cluster.output.properties.apiServerAccessProfile.enableVnetIntegration, false) == true
  api_server_vnet_integration_enabled = local.api_server_vnet_integration_active || (
    local.api_server_vnet_integration_supported &&
    (!data.azapi_resource.cluster.exists || var.convert_to_api_server_vnet_integration)
  )
  api_server_slot_cidr        = local.api_server_vnet_integration_enabled ? cidrsubnet(local.infrastructure_cidr, local.infrastructure_subnet_newbits, 6) : null
  api_server_frontend_pattern = "(?i)/loadBalancers/kube-apiserver/frontendIPConfigurations/"
  api_server_addresses = [
    for ip_configuration in try(data.azapi_resource_action.api_server_subnet[0].output.properties.ipConfigurations, []) :
    ip_configuration.properties.privateIPAddress
    if can(regex(local.api_server_frontend_pattern, ip_configuration.id))
  ]
  api_server_private_ip = one(local.api_server_addresses)
}

# azurerm's virtual network data source has no encryption attribute.
data "azapi_resource" "existing_vnet" {
  count                  = local.use_existing_vnet ? 1 : 0
  type                   = "Microsoft.Network/virtualNetworks@2024-05-01"
  resource_id            = var.existing_vnet_id
  response_export_values = ["properties.encryption"]
}

# The cluster as it is before this plan. The ID is built from names: a reference to
# the cluster would delay the read until after every cluster change.
data "azapi_resource" "cluster" {
  type                   = "Microsoft.ContainerService/managedClusters@2026-07-01"
  resource_id            = "/subscriptions/${data.azurerm_client_config.current.subscription_id}/resourceGroups/ryvn-rg-${var.environment_name}/providers/Microsoft.ContainerService/managedClusters/${local.cluster_name}"
  ignore_not_found       = true
  response_export_values = ["properties.provisioningState", "properties.apiServerAccessProfile.enableVnetIntegration"]
}

resource "azurerm_subnet" "api_server" {
  count                = local.api_server_vnet_integration_enabled ? 1 : 0
  name                 = "apiserver"
  virtual_network_name = local.resolved_vnet_name
  resource_group_name  = local.resolved_vnet_rg
  address_prefixes     = ["${cidrhost(local.api_server_slot_cidr, 0)}/28"]

  delegation {
    name = "aks-apiserver"
    service_delegation {
      name    = "Microsoft.ContainerService/managedClusters"
      actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
    }
  }
}

# AKS gives the API server's internal load balancer an address in this subnet.
# The subnet's expanded IP configurations carry it, and reading them needs only
# subnets/read, which the provisioner role has. depends_on reads them after every
# cluster change, once the load balancer exists.
data "azapi_resource_action" "api_server_subnet" {
  count                  = local.api_server_vnet_integration_enabled ? 1 : 0
  type                   = "Microsoft.Network/virtualNetworks/subnets@2024-05-01"
  resource_id            = azurerm_subnet.api_server[0].id
  method                 = "GET"
  query_parameters       = { "$expand" = ["ipConfigurations"] }
  response_export_values = ["properties.ipConfigurations"]

  depends_on = [module.aks]

  lifecycle {
    postcondition {
      condition     = length([for c in try(self.output.properties.ipConfigurations, []) : c if can(regex(local.api_server_frontend_pattern, c.id))]) == 1
      error_message = "The API server subnet has no internal load balancer address from AKS."
    }
  }
}
