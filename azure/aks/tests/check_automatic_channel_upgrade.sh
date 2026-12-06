#!/usr/bin/env bash
set -euo pipefail

# Plans a new cluster, then applies a copy of the module that sets 1.34 on the
# control plane and every node pool with the patch channel, and plans the
# module over that state to check that only the upgrade channel changes.

module_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT

root="$work_dir/root"
mkdir -p "$root/.terraform"
(cd "$module_dir" && tar --exclude=./.terraform --exclude='./terraform.tfstate*' -cf - .) | tar -C "$root" -xf -
cp -r "$module_dir/.terraform/modules" "$root/.terraform/modules"
ln -s "$module_dir/.terraform/providers" "$root/.terraform/providers"

pinned="$root/pinned_fixture"
mkdir "$pinned"
(cd "$module_dir" && tar --exclude=./.terraform --exclude=./tests --exclude='./terraform.tfstate*' -cf - .) | tar -C "$pinned" -xf -
sed -E -i \
  -e 's/^( *(kubernetes_version|orchestrator_version) *= *)null$/\1"1.34"/' \
  -e 's/^( *automatic_channel_upgrade *= *)"stable"$/\1"patch"/' \
  "$pinned/aks.tf"
[ "$(grep -cE '^ *(kubernetes_version|orchestrator_version) *= *"1\.34"$' "$pinned/aks.tf")" -eq 3 ] &&
  grep -qE '^ *automatic_channel_upgrade *= *"patch"$' "$pinned/aks.tf" || {
  echo "Could not build the pinned fixture from aks.tf" >&2
  exit 1
}

{
  sed '/^run "/,$d' "$module_dir/tests/automatic_channel_upgrade.tftest.hcl"
  cat <<'HCL'
run "apply_existing_pinned_cluster" {
  command   = apply
  state_key = "existing"

  module {
    source = "./pinned_fixture"
  }
}

run "plan_existing_cluster" {
  command   = plan
  state_key = "existing"
}
HCL
} > "$root/tests/existing_cluster.tftest.hcl"

terraform -chdir="$root" init -backend=false -input=false >/dev/null
terraform -chdir="$root" test \
  -filter=tests/automatic_channel_upgrade.tftest.hcl \
  -filter=tests/existing_cluster.tftest.hcl \
  -verbose -json >"$work_dir/test.json" || true
jq -se '
    def require($condition; $message): if $condition then . else error($message) end;
    ([.[] | select(.type == "test_run" and .test_run.status != null) | .test_run.status] | all(. == "pass")) as $passed |
    ([.[] | select(.type == "test_plan") | {key: .["@testrun"], value: .test_plan.resource_changes}] | from_entries) as $plans |
    def after($run; $address): [$plans[$run][] | select(.address == $address)][0].change.after;
    def cluster($run): after($run; "module.aks.azurerm_kubernetes_cluster.main");
    def pool($run; $name): after($run; "module.aks.azurerm_kubernetes_cluster_node_pool.node_pool_create_before_destroy[\"" + $name + "\"]");
    def versions($run): [cluster($run).kubernetes_version, cluster($run).default_node_pool[0].orchestrator_version,
      pool($run; "application").orchestrator_version, pool($run; "sandbox").orchestrator_version];
    def version_updates($run): [$plans[$run][] | select(.address | test("azapi_update_resource\\.(aks_cluster_default_nodepool_version|node_pool_version)"))];
    def changed($run): [$plans[$run][] | select(.change.actions != ["no-op"])];
    def managed_changes($run): [changed($run)[] | select(.mode == "managed")];
    ([.[] | select(.type == "test_state" and .["@testrun"] == "apply_existing_pinned_cluster")][0].test_state.root_module.child_modules[] |
      select(.address == "module.aks") | .resources | map({key: .address, value: .values}) | from_entries) as $pinned |
    def pinned_pool($name): $pinned["module.aks.azurerm_kubernetes_cluster_node_pool.node_pool_create_before_destroy[\"" + $name + "\"]"];
    require($passed; "A test run failed") |
    require($pinned["module.aks.azurerm_kubernetes_cluster.main"] as $cluster | $cluster.automatic_upgrade_channel == "patch" and
      [$cluster.kubernetes_version, $cluster.default_node_pool[0].orchestrator_version,
        pinned_pool("application").orchestrator_version, pinned_pool("sandbox").orchestrator_version] == ["1.34", "1.34", "1.34", "1.34"];
      "The pinned fixture must use the patch channel with 1.34 everywhere") |
    (changed("plan_existing_cluster")[] | select(.address == "module.aks.azurerm_kubernetes_cluster.main") | .change) as $cluster_change |
    require(cluster("plan_new_cluster").automatic_upgrade_channel == "stable" and versions("plan_new_cluster") == [null, null, null, null] and
      version_updates("plan_new_cluster") == [];
      "A new cluster must use the stable channel with null versions") |
    require([managed_changes("plan_existing_cluster")[] | select(.type | test("^azurerm_kubernetes_cluster"))] | map(.address) == ["module.aks.azurerm_kubernetes_cluster.main"];
      "An existing cluster must not change a node pool") |
    require($cluster_change.actions == ["update"] and
      ([$cluster_change.before | keys[] | select($cluster_change.before[.] != $cluster_change.after[.])] == ["automatic_upgrade_channel"]) and
      $cluster_change.after.automatic_upgrade_channel == "stable";
      "An existing cluster must update only its upgrade channel") |
    require(versions("plan_existing_cluster") == ["1.34", "1.34", "1.34", "1.34"];
      "An existing cluster must keep its cluster and node pool versions in state") |
    require([managed_changes("plan_existing_cluster")[] | select(.type | test("^azurerm_|^azapi_resource$"))] | all(.change.actions == ["update"]);
      "An existing cluster must not create, replace or delete an Azure resource") |
    require([managed_changes("plan_existing_cluster")[] | select(.address != "module.aks.azurerm_kubernetes_cluster.main") | .address |
      select(test("^module\\.aks\\.(null_resource\\.(kubernetes_version_keeper|orchestrator_version_keeper|node_pool_orchestrator_version_keeper)|time_sleep\\.interval_before_cluster_update|azapi_update_resource\\.(aks_cluster_post_create|aks_cluster_default_nodepool_version|node_pool_version))") | not)] == [];
      "An existing cluster may only change its upgrade channel and the upstream version-tracking helpers") |
    "Automatic channel upgrade assertions passed"
  ' "$work_dir/test.json"
