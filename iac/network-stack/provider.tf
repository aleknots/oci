terraform {
  # 1.12+ é necessário para o backend nativo "oci" (state no Object Storage com lock).
  required_version = ">= 1.12.0"

  required_providers {
    oci = {
      source  = "oracle/oci"
      version = "~> 9.11" # aceita 9.x a partir da 9.11; bloqueia a 10.0 (possíveis quebras)
    }
  }

  # State no bucket da remote-backend-stack, chave network-stack/terraform.tfstate.
  # A pipeline gera o backend.hcl a partir dos secrets.
  backend "oci" {}
}

provider "oci" {
  tenancy_ocid     = var.tenancy_ocid
  user_ocid        = var.user_ocid
  fingerprint      = var.fingerprint
  private_key_path = var.private_key_path
  region           = var.region
}
