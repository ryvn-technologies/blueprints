output "pulumi_backend_url" {
  value = try(module.state_backend[0].backend_url, null)
}

output "pulumi_secrets_provider" {
  value = try(module.state_backend[0].secrets_provider, null)
}

# Cluster outputs
output "cluster_endpoint" {
  description = "Endpoint for your Kubernetes API server"
  value       = module.gke.endpoint
  sensitive   = true
}

output "cluster_endpoint_dns" {
  description = "DNS-based endpoint for your Kubernetes API server, gated by IAM"
  value       = module.gke.endpoint_dns
}

output "cluster_ca_certificate" {
  description = "Base64 encoded certificate data required to communicate with the cluster"
  value       = module.gke.ca_certificate
  sensitive   = true
}

output "cluster_name" {
  description = "The name of the GKE cluster"
  value       = module.gke.name
}

output "runner" {
  description = "Settings of the short-lived VM that installs the agent from inside the network"
  value = {
    service_account_email = module.runner.service_account_email
    subnetwork            = local.subnet_self_link
    network_tags          = local.node_network_tags
    zones                 = local.zones
    # The system node pool's machine type, which these zones are known to offer.
    machine_type = local.node_pools["system"].machine_type
    image        = module.runner.image
  }
}

output "cluster_oidc_issuer_url" {
  description = "Public OIDC issuer URL for Kubernetes service account tokens"
  value       = "https://container.googleapis.com/v1/projects/${var.project_id}/locations/${module.gke.location}/clusters/${module.gke.name}"
}

output "cluster_region" {
  description = "The GCP region where the GKE cluster is deployed"
  value       = var.region
}

output "deletion_protection" {
  description = "Whether the cluster and populated DNS zones are protected from deletion. Ryvn refuses to deprovision the environment while this is true."
  value       = var.deletion_protection
}

output "cluster_secrets_encryption" {
  description = "Kubernetes Secrets encryption: whether a Cloud KMS key is in use and which one. key_name is null when Secrets use Google's default encryption only."
  value = {
    customer_managed_key = local.cluster_secrets_encrypted
    key_name             = local.cluster_secrets_kms_key
  }
}

# VPC outputs
output "vpc" {
  description = "A map of vpc attributes including network details, subnets, and secondary ranges"
  value = {
    # Core VPC information
    name       = local.network_name
    id         = local.network_id
    self_link  = local.network_self_link # Required for many GCP resources
    project_id = local.network_project_id
    # True for a Shared VPC network, which belongs to the host project.
    shared = local.network_project_id != var.project_id

    # Flattened subnet lists for easy consumption
    subnet_ids   = [local.subnet_id]
    subnet_cidrs = [local.subnet_ip_cidr]

    # Detailed subnet information
    subnets = [{
      name   = local.subnet_name
      id     = local.subnet_id
      cidr   = local.subnet_ip_cidr
      region = var.region
    }]
    nat_public_ips = local.outbound_ips
    outbound_ips   = local.outbound_ips

    # GCP-specific secondary ranges for GKE
    secondary_ranges = {
      pods = {
        name = local.pods_range_name
        cidr = local.pods_cidr
      }
      services = {
        name = local.svc_range_name
        cidr = local.svc_cidr
      }
    }
  }
}

output "outbound_ips" {
  description = "Stable root Cloud NAT public IPs for direct tuples and inspected web traffic; unaffected by egress firewall toggles. Empty when outbound_ips_known is false."
  value       = local.outbound_ips
}

output "outbound_ips_known" {
  description = "Whether the module can determine this environment's outbound IPs. False with existing_network, where traffic leaves through the caller's network and the addresses belong to it. An empty outbound_ips is then 'managed elsewhere', not 'none'."
  value       = !local.uses_existing_network
}

# DNS outputs
output "public_domain" {
  description = "The public domain for the cluster"
  value = var.skip_dns_provisioning ? null : {
    name        = trim(google_dns_managed_zone.public[0].dns_name, ".")
    fqdn        = google_dns_managed_zone.public[0].dns_name
    id          = google_dns_managed_zone.public[0].id
    nameservers = google_dns_managed_zone.public[0].name_servers
  }
}

output "internal_domain" {
  description = "The internal domain for the cluster"
  value = var.skip_dns_provisioning ? null : {
    name = trim(google_dns_managed_zone.internal[0].dns_name, ".")
    fqdn = google_dns_managed_zone.internal[0].dns_name
    id   = google_dns_managed_zone.internal[0].id
  }
}

# Service account outputs
output "ryvn_agent_service_account_email" {
  description = "Email of the GCP service account for ryvn-agent"
  value       = google_service_account.ryvn_agent.email
}

output "external_dns_service_account_email" {
  description = "Email of the GCP service account for external-dns"
  value       = google_service_account.external_dns.email
}

output "cert_manager_service_account_email" {
  description = "Email of the GCP service account for cert-manager"
  value       = google_service_account.cert_manager.email
}

output "ryvn_agent_service_account" {
  description = "The service account details for Ryvn Agent (GCP equivalent of IAM role)"
  value = {
    email     = google_service_account.ryvn_agent.email
    id        = google_service_account.ryvn_agent.id
    unique_id = google_service_account.ryvn_agent.unique_id
  }
}

output "cert_manager_identity" {
  description = "The service account details for cert-manager (GCP equivalent of a managed identity)"
  value = {
    email     = google_service_account.cert_manager.email
    id        = google_service_account.cert_manager.id
    unique_id = google_service_account.cert_manager.unique_id
  }
}
