mock_provider "google" {
  mock_data "google_compute_subnetwork" {
    defaults = {
      name                     = "shared-subnet"
      id                       = "projects/network-project/regions/us-central1/subnetworks/shared-subnet"
      self_link                = "https://www.googleapis.com/compute/v1/projects/network-project/regions/us-central1/subnetworks/shared-subnet"
      network                  = "https://www.googleapis.com/compute/v1/projects/network-project/global/networks/shared-net"
      ip_cidr_range            = "10.10.0.0/24"
      private_ip_google_access = true
      secondary_ip_range = [
        { range_name = "pods", ip_cidr_range = "10.20.0.0/18", reserved_internal_range = "" },
        { range_name = "services", ip_cidr_range = "10.30.0.0/20", reserved_internal_range = "" },
      ]
    }
  }

  mock_resource "google_service_account" {
    defaults = {
      email  = "ryvn-mock@test-project.iam.gserviceaccount.com"
      member = "serviceAccount:ryvn-mock@test-project.iam.gserviceaccount.com"
      name   = "projects/test-project/serviceAccounts/ryvn-mock@test-project.iam.gserviceaccount.com"
    }
  }
  mock_resource "google_network_security_firewall_endpoint" {
    defaults = { state = "ACTIVE", reconciling = false }
  }
  mock_resource "google_network_security_firewall_endpoint_association" {
    defaults = { state = "ACTIVE", reconciling = false }
  }

  mock_data "google_client_openid_userinfo" {
    defaults = {
      email = "terraform@example.iam.gserviceaccount.com"
    }
  }

  mock_data "google_container_engine_versions" {
    defaults = {
      latest_master_version = "1.37.0-gke.1000000"
      release_channel_default_version = {
        REGULAR = "1.36.3-gke.1640000"
      }
      release_channel_latest_version = {
        REGULAR = "1.36.3-gke.1767000"
      }
    }
  }

  mock_data "google_compute_zones" {
    defaults = {
      names = ["us-central1-a", "us-central1-b", "us-central1-c"]
    }
  }

  mock_resource "google_compute_global_address" {
    defaults = {
      address = "10.21.0.0"
    }
  }

  mock_resource "google_compute_address" {
    defaults = {
      address = "10.0.0.250"
    }
  }
}

mock_provider "google-beta" {}
mock_provider "kubernetes" {}
mock_provider "random" {}

variables {
  environment          = "eg"
  project_id           = "service-project"
  region               = "us-central1"
  zones                = ["us-central1-a"]
  public_root_domain   = "test.example.invalid"
  internal_root_domain = "test.internal"

  existing_network = {
    subnetwork      = "projects/network-project/regions/us-central1/subnetworks/shared-subnet"
    pods_range_name = "pods"
    network_tags    = ["egress-internet"]
  }
}

run "unset_keeps_ryvn_created_network" {
  command = plan

  variables {
    existing_network = null
  }

  assert {
    condition     = length(module.gcp-network) == 1 && length(google_compute_router_nat.nat) == 1 && length(google_service_networking_connection.private_services_access) == 1
    error_message = "Without existing_network, the module must create the network, NAT and private services access range."
  }

  assert {
    condition     = local.network_project_id == "service-project" && local.svc_range_name == "services-ranges-eg" && !output.vpc.shared
    error_message = "Without existing_network, the cluster must use the created network and Services range."
  }
}

run "existing_network_creates_no_network_resources" {
  command = plan

  assert {
    condition = (
      length(module.gcp-network) == 0 &&
      length(google_compute_global_address.private_services_access) == 0 &&
      length(google_service_networking_connection.private_services_access) == 0 &&
      length(google_compute_address.nat) == 0 &&
      length(google_compute_router.router) == 0 &&
      length(google_compute_router_nat.nat) == 0
    )
    error_message = "existing_network must not create a VPC, subnet, firewall rules, private services access range or NAT."
  }

  assert {
    condition     = local.network_project_id == "network-project" && local.network_name == "shared-net" && local.subnet_name == "shared-subnet"
    error_message = "The cluster must use the network project, network and subnet from the subnetwork path."
  }

  assert {
    condition     = local.pods_range_name == "pods" && local.svc_range_name == null
    error_message = "Without services_range_name, GKE must use its managed Services range."
  }

  assert {
    condition     = one(one(google_dns_managed_zone.internal[0].private_visibility_config).networks).network_url == "https://www.googleapis.com/compute/v1/projects/network-project/global/networks/shared-net"
    error_message = "The private zone must bind to the subnet's network."
  }

  assert {
    condition = (
      output.vpc.project_id == "network-project" &&
      output.vpc.shared &&
      output.vpc.subnets[0].cidr == "10.10.0.0/24" &&
      output.vpc.secondary_ranges.pods.cidr == "10.20.0.0/18" &&
      output.vpc.secondary_ranges.services.cidr == null &&
      length(output.vpc.nat_public_ips) == 0 &&
      length(output.outbound_ips) == 0 &&
      !output.outbound_ips_known
    )
    error_message = "The vpc output must describe the existing subnet and report no module-owned NAT IPs."
  }

  assert {
    condition     = output.runner.subnetwork == local.existing_subnet.self_link && output.runner.network_tags == tolist(["egress-internet"])
    error_message = "The runner VM must use the existing subnet and the nodes' network tags, so routes and firewall rules that select the nodes by tag select it too."
  }
}

run "existing_network_with_services_range" {
  command = plan

  variables {
    existing_network = {
      subnetwork          = "projects/network-project/regions/us-central1/subnetworks/shared-subnet"
      pods_range_name     = "pods"
      services_range_name = "services"
    }
  }

  assert {
    condition     = local.svc_range_name == "services" && output.vpc.secondary_ranges.services.cidr == "10.30.0.0/20"
    error_message = "A caller-supplied Services range must be passed to GKE."
  }
}

run "rejects_unknown_pods_range" {
  command = plan

  variables {
    existing_network = {
      subnetwork      = "projects/network-project/regions/us-central1/subnetworks/shared-subnet"
      pods_range_name = "missing"
    }
  }

  expect_failures = [data.google_compute_subnetwork.existing]
}

run "rejects_other_region" {
  command = plan

  variables {
    existing_network = {
      subnetwork      = "projects/network-project/regions/us-east1/subnetworks/shared-subnet"
      pods_range_name = "pods"
    }
  }

  expect_failures = [data.google_compute_subnetwork.existing]
}

run "rejects_module_created_network" {
  command = plan

  variables {
    existing_network = {
      subnetwork      = "projects/service-project/regions/us-central1/subnetworks/gke-subnet-eg"
      pods_range_name = "pods"
    }
  }

  override_data {
    target = data.google_compute_subnetwork.existing
    values = {
      network = "https://www.googleapis.com/compute/v1/projects/service-project/global/networks/gke-network-eg"
      secondary_ip_range = [
        { range_name = "pods", ip_cidr_range = "10.20.0.0/18", reserved_internal_range = "" },
      ]
    }
  }

  expect_failures = [data.google_compute_subnetwork.existing]
}

run "rejects_shared_subnet_without_private_google_access" {
  command = plan

  override_data {
    target = data.google_compute_subnetwork.existing
    values = {
      network                  = "https://www.googleapis.com/compute/v1/projects/network-project/global/networks/shared-net"
      private_ip_google_access = false
      secondary_ip_range = [
        { range_name = "pods", ip_cidr_range = "10.20.0.0/18", reserved_internal_range = "" },
      ]
    }
  }

  expect_failures = [data.google_compute_subnetwork.existing]
}

run "rejects_invalid_network_tag" {
  command = plan

  variables {
    existing_network = {
      subnetwork      = "projects/network-project/regions/us-central1/subnetworks/shared-subnet"
      pods_range_name = "pods"
      network_tags    = ["Egress_Internet"]
    }
  }

  expect_failures = [var.existing_network]
}

run "rejects_malformed_subnetwork" {
  command = plan

  variables {
    existing_network = {
      subnetwork      = "shared-subnet"
      pods_range_name = "pods"
    }
  }

  expect_failures = [var.existing_network]
}

run "rejects_project_number_in_subnetwork" {
  command = plan

  variables {
    existing_network = {
      subnetwork      = "projects/123456789012/regions/us-central1/subnetworks/shared-subnet"
      pods_range_name = "pods"
    }
  }

  expect_failures = [var.existing_network]
}

run "rejects_egress_firewall" {
  command = plan

  variables {
    egress_firewall = {
      enabled            = true
      cluster_policy_key = "cluster"
      policies = {
        cluster = {
          domain_allow = {
            vendor = { domains = ["api.vendor.example.invalid"], protocol = "https" }
          }
        }
      }
    }
  }

  expect_failures = [data.google_compute_subnetwork.existing]
}

run "rejects_additional_subnet_groups" {
  command = plan

  variables {
    additional_subnet_groups = [{ name = "batch", ipv4_prefix_length = 26 }]
  }

  expect_failures = [data.google_compute_subnetwork.existing]
}
