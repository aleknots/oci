# ------------------------------------------------------------------------------
# NOMES E FAIXAS POR REGIÃO
# Cada conta/região ganha um código de 3 letras (iad = Ashburn, mad = Madrid) que
# entra no nome dos recursos, e uma faixa de IP própria (sem sobreposição entre
# contas, o que permite ligar as redes no futuro).
# ------------------------------------------------------------------------------
locals {
  region_codes = {
    "us-ashburn-1"   = "iad"
    "us-phoenix-1"   = "phx"
    "us-sanjose-1"   = "sjc"
    "us-chicago-1"   = "ord"
    "sa-saopaulo-1"  = "gru"
    "sa-vinhedo-1"   = "vcp"
    "eu-frankfurt-1" = "fra"
    "eu-madrid-1"    = "mad"
    "eu-madrid-3"    = "mad"
  }
  # Região fora da lista: 3 primeiras letras da cidade (ex.: eu-paris-1 -> par)
  region_code = lookup(local.region_codes, var.region, substr(split("-", var.region)[1], 0, 3))
}

locals {
  # VCN /16 por região; as sub-redes são a .1 (pública) e a .2 (privada) dentro dela.
  vcn_cidrs = {
    iad = "10.10.0.0/16"
    mad = "10.20.0.0/16"
  }
  vcn_cidr            = var.vcn_cidr != "" ? var.vcn_cidr : lookup(local.vcn_cidrs, local.region_code, "10.0.0.0/16")
  public_subnet_cidr  = cidrsubnet(local.vcn_cidr, 8, 1)
  private_subnet_cidr = cidrsubnet(local.vcn_cidr, 8, 2)
}
