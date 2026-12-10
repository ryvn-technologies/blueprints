# wafv2

Vendored from the root module and the `modules/ip-set` submodule of [aws-ss/terraform-aws-wafv2](https://github.com/aws-ss/terraform-aws-wafv2/tree/v4.2.0) at `v4.2.0` (commit `ee7aa9ef7d6d1c54da06e9c7d9d4aeaf2727ed15`), licensed under Apache-2.0 (see `LICENSE`).

Three changes from upstream:

- `main.tf` and `variables.tf` add the `data_protection_config` variable, which sets the `data_protection_config` block of `aws_wafv2_web_acl`. Upstream has no input for that block.
- `modules/ip-set/main.tf` sets `create_before_destroy` on `aws_wafv2_ip_set`, so Terraform updates the web ACL before it deletes an IP set that a rule no longer uses. Upstream deletes the IP set first, and AWS rejects that delete while the web ACL still uses the IP set.
- `main.tf` sets `create_before_destroy` on `aws_wafv2_web_acl`, for the same reason: Terraform updates the resource that uses the web ACL before it deletes the web ACL.
