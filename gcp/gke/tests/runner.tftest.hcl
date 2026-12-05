mock_provider "google" {
  mock_data "google_container_engine_versions" {
    defaults = {
      release_channel_default_version = { REGULAR = "1.36.3-gke.1640000" }
      release_channel_latest_version  = { REGULAR = "1.36.3-gke.1767000" }
    }
  }
  mock_data "google_client_openid_userinfo" {
    defaults = {
      email = "terraform@example.iam.gserviceaccount.com"
    }
  }
}

# Tag IDs are known only after an apply. Both conditions use them.
override_resource {
  target          = module.runner.google_tags_tag_key.runner_access
  override_during = plan
  values          = { id = "tagKeys/1" }
}

override_resource {
  target          = module.runner.google_tags_tag_value.runner_access
  override_during = plan
  values          = { id = "tagValues/2" }
}

mock_provider "google-beta" {}
mock_provider "kubernetes" {}
mock_provider "random" {}

variables {
  environment          = "test-env"
  project_id           = "test-project"
  region               = "us-central1"
  zones                = ["us-central1-a", "us-central1-b"]
  public_root_domain   = "test.example.com"
  internal_root_domain = "test.internal"
}

run "provisioner_can_manage_only_runner_vms" {
  command = plan

  assert {
    condition     = module.runner.provisioner_binding.member == "serviceAccount:terraform@example.iam.gserviceaccount.com"
    error_message = "The identity that applies the platform should get the runner VM role, so its own role needs no update."
  }

  assert {
    condition     = strcontains(module.runner.provisioner_binding.condition[0].expression, "startsWith(\"runner-\")")
    error_message = "The runner VM role should apply only to instances and disks named runner-*."
  }

  assert {
    condition     = output.runner.zones == tolist(["us-central1-a", "us-central1-b"]) && output.runner.machine_type != "" && output.runner.image != ""
    error_message = "The runner output should carry the zones and the VM settings."
  }
}

run "runner_can_access_only_its_cluster" {
  command = plan

  assert {
    condition     = module.runner.cluster_binding.condition[0].expression == "resource.matchTagId('tagKeys/1', 'tagValues/2')"
    error_message = "The runner's cluster grant should apply only to the cluster with the runner tag."
  }
}
