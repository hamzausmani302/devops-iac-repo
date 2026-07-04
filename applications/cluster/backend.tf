terraform {
  # Intentionally empty (partial configuration). Each client supplies its own
  # bucket/key/region at `terraform init` time from the infra repo, e.g.:
  #
  #   terraform init \
  #     -backend-config="bucket=terraform-iac-bucket-1234567890" \
  #     -backend-config="key=state/<client>/cluster/terraform.tfstate" \
  #     -backend-config="region=us-east-1"
  #
  # or via a per-client *.s3.tfbackend file passed as -backend-config=<file>.
  backend "s3" {}
}
