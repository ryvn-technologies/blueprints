module "runner" {
  source = "./modules/runner"

  cluster_name = local.cluster_name
  cluster_id   = module.aks.aks_id
  location     = var.location
  tags         = local.tags
}
