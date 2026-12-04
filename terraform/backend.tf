terraform {
  backend "s3" {
    # bootstrap-state.sh replaces this placeholder with your bucket name.
    bucket       = "blue-green-tfstate-560324877984-ap-south-1"
    key          = "blue-green/dev/terraform.tfstate"
    region       = "ap-south-1"
    encrypt      = true
    use_lockfile = true
  }
}
