terraform {
  required_version = ">= 1.12.0"

  required_providers {
    oci = {
      source  = "oracle/oci"
      version = "~> 9.11"
    }
  }

  # Esta stack cria o próprio bucket de state, então o state DELA fica local
  # (problema do "ovo e da galinha"). Na pipeline, se o state local não existir,
  # o workflow importa o bucket já existente antes do plan.
}

provider "oci" {
  tenancy_ocid     = var.tenancy_ocid
  user_ocid        = var.user_ocid
  fingerprint      = var.fingerprint
  private_key_path = var.private_key_path
  region           = var.region
}
