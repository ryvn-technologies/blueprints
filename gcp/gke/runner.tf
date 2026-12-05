module "runner" {
  source = "./modules/runner"

  project_id  = var.project_id
  environment = var.environment
  # The cluster's name, known before the cluster exists. The grants then exist
  # long before the first runner VM needs them.
  cluster_name                      = "ryvn-gke-${var.environment}"
  cluster_id                        = module.gke.cluster_id
  cluster_location                  = module.gke.location
  provisioner_service_account_email = local.current_sa
}
