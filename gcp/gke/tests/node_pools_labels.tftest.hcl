mock_provider "google" {
  mock_resource "google_compute_global_address" {
    defaults = {
      address = "10.21.0.0"
    }
  }

  mock_data "google_client_openid_userinfo" {
    defaults = {
      email = "terraform@example.iam.gserviceaccount.com"
    }
  }

  mock_data "google_container_engine_versions" {
    defaults = {
      release_channel_default_version = {
        REGULAR = "1.36.3-gke.1640000"
      }
      release_channel_latest_version = {
        REGULAR = "1.36.3-gke.1767000"
      }
    }
  }

  # Mocked strings fail the provider's IAM member validation on apply.
  mock_resource "google_service_account" {
    defaults = {
      name   = "projects/test-project/serviceAccounts/gke-test-sa@test-project.iam.gserviceaccount.com"
      email  = "gke-test-sa@test-project.iam.gserviceaccount.com"
      member = "serviceAccount:gke-test-sa@test-project.iam.gserviceaccount.com"
    }
  }
}

mock_provider "google-beta" {}
mock_provider "kubernetes" {}
mock_provider "random" {}

variables {
  environment          = "test-env"
  project_id           = "test-project"
  region               = "us-central1"
  zones                = ["us-central1-a"]
  public_root_domain   = "test.example.invalid"
  internal_root_domain = "test.internal"
}

run "defaults_unchanged_when_no_user_labels_are_set" {
  command = plan

  variables {
    node_pools = {
      batch = {
        machine_type = "e2-standard-4"
      }
    }
  }

  assert {
    condition     = local.node_pools_labels == local.default_node_pools_labels
    error_message = "Pools without user labels should keep only the default labels."
  }
}

run "pool_without_labels_and_null_label_map_entry" {
  command = plan

  variables {
    node_pools = {
      application = {
        machine_type = "e2-standard-4"
      }
    }
    node_pools_labels = {
      application = null
    }
  }

  assert {
    condition     = local.node_pools_labels == local.default_node_pools_labels
    error_message = "Omitting labels on a pool and passing a null entry in node_pools_labels should keep only the default labels."
  }
}

run "inline_labels_merge_with_built_in_pool_defaults" {
  command = plan

  variables {
    node_pools = {
      application = {
        labels = {
          tier = "web"
        }
      }
    }
  }

  assert {
    condition = local.node_pools_labels["application"] == {
      "ryvn.app/node-group-name" = "application"
      tier                       = "web"
    }
    error_message = "node_pools.<pool>.labels should merge with the built-in pool's default labels."
  }
}

run "inline_labels_apply_to_custom_pool" {
  command = plan

  variables {
    node_pools = {
      batch = {
        machine_type = "e2-standard-4"
        labels = {
          workload = "batch"
        }
      }
    }
  }

  assert {
    condition = local.node_pools_labels["batch"] == {
      workload = "batch"
    }
    error_message = "node_pools.<pool>.labels should apply to custom pools."
  }
}

run "node_pools_labels_merges_with_defaults" {
  command = plan

  variables {
    node_pools_labels = {
      system = {
        role = "core"
      }
    }
  }

  assert {
    condition = local.node_pools_labels["system"] == {
      "ryvn.app/node-group-name" = "system"
      role                       = "core"
    }
    error_message = "node_pools_labels should continue to merge with default pool labels."
  }
}

run "different_pools_may_use_different_label_inputs" {
  command = plan

  variables {
    node_pools = {
      application = {
        labels = {
          tier = "web"
        }
      }
    }
    node_pools_labels = {
      system = {
        role = "core"
      }
    }
  }

  assert {
    condition = (
      local.node_pools_labels["application"] == {
        "ryvn.app/node-group-name" = "application"
        tier                       = "web"
      } &&
      local.node_pools_labels["system"] == {
        "ryvn.app/node-group-name" = "system"
        role                       = "core"
      }
    )
    error_message = "Setting labels via node_pools.<pool>.labels on one pool and node_pools_labels on another should succeed."
  }
}

run "rejects_same_built_in_pool_in_both_inputs" {
  command = plan

  variables {
    node_pools = {
      application = {
        labels = {
          tier = "web"
        }
      }
    }
    node_pools_labels = {
      application = {
        team = "app"
      }
    }
  }

  expect_failures = [var.node_pools]
}

run "rejects_same_custom_pool_in_both_inputs" {
  command = plan

  variables {
    node_pools = {
      batch = {
        machine_type = "e2-standard-4"
        labels = {
          a = "1"
        }
      }
    }
    node_pools_labels = {
      batch = {
        b = "2"
      }
    }
  }

  expect_failures = [var.node_pools]
}
