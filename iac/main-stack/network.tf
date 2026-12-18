# ------------------------------------------------------------------------------
# REDE: vem da network-stack (state separado), lida via terraform_remote_state.
# Esta stack não cria nem altera rede: só usa os IDs publicados nos outputs de
# iac/network-stack/outputs.tf. Rode a network-stack (apply) antes desta.
# ------------------------------------------------------------------------------
data "oci_objectstorage_namespace" "ns" {
  compartment_id = var.tenancy_ocid
}

data "terraform_remote_state" "network" {
  backend = "oci"

  config = {
    bucket           = var.bucket_name
    namespace        = data.oci_objectstorage_namespace.ns.namespace
    key              = "network-stack/terraform.tfstate"
    region           = var.region
    auth             = "APIKey"
    tenancy_ocid     = var.tenancy_ocid
    user_ocid        = var.user_ocid
    fingerprint      = var.fingerprint
    private_key_path = var.private_key_path
  }

  # Sem a network-stack aplicada, os outputs vêm nulos e a precondition do
  # Bastion (main.tf) explica o que fazer, em vez de um erro genérico.
  defaults = {
    vcn_id              = null
    public_subnet_id    = null
    private_subnet_id   = null
    public_subnet_cidr  = null
    private_subnet_cidr = null
  }
}

locals {
  vcn_id            = data.terraform_remote_state.network.outputs.vcn_id
  public_subnet_id  = data.terraform_remote_state.network.outputs.public_subnet_id
  private_subnet_id = data.terraform_remote_state.network.outputs.private_subnet_id
  network_ready     = local.vcn_id != null && local.public_subnet_id != null && local.private_subnet_id != null
}
