output "resource_group_id" {
  description = "Resource ID of the group where the provisioner launches runner VMs."
  value       = azurerm_resource_group.runner.id
}

output "identity_id" {
  description = "Resource ID of the managed identity attached to each runner VM."
  value       = azurerm_user_assigned_identity.runner.id
}

output "identity_client_id" {
  description = "Client ID the runner uses to request an AKS token from the instance metadata service."
  value       = azurerm_user_assigned_identity.runner.client_id
}

output "image" {
  description = "Azure Linux 3 x86 Gen2 Marketplace image for Trusted Launch."
  value = {
    publisher = "MicrosoftCBLMariner"
    offer     = "azure-linux-3"
    sku       = "azure-linux-3-gen2"
    version   = "latest"
  }
}
