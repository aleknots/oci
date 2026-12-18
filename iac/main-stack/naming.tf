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
  # IPs fixos derivados das sub-redes da network-stack: Bastion .5 na pública,
  # master .11 e workers .12 a .19 na privada (ex.: Ashburn 10.10.1.5 e 10.10.2.11).
  # Nó único público (single_public_node): master .11 na pública (ex.: Madrid 10.20.1.11).
  bastion_ip = try(cidrhost(data.terraform_remote_state.network.outputs.public_subnet_cidr, 5), null)
  master_ip = try(cidrhost(var.single_public_node
    ? data.terraform_remote_state.network.outputs.public_subnet_cidr
  : data.terraform_remote_state.network.outputs.private_subnet_cidr, 11), null)

  bastion_name = "srv-bst-${local.region_code}-01"
  master_name  = "srv-k8s-${local.region_code}-01"
}
