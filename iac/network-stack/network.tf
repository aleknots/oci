# Virtual Cloud Network (VCN)
resource "oci_core_vcn" "lab_vcn" {
  cidr_block     = "10.0.0.0/16"
  compartment_id = var.compartment_ocid
  display_name   = "lab-vcn"
  dns_label      = "labvcn"

  freeform_tags = local.network_tags
  defined_tags  = local.defined_tags

  lifecycle {
    ignore_changes = [defined_tags["Oracle-Tags.CreatedBy"], defined_tags["Oracle-Tags.CreatedOn"]]
  }
}

# ------------------------------------------------------------------------------
# GATEWAYS
# ------------------------------------------------------------------------------

# Internet Gateway (para a Subnet Pública onde fica o Bastion)
resource "oci_core_internet_gateway" "lab_igw" {
  compartment_id = var.compartment_ocid
  display_name   = "lab-igw"
  vcn_id         = oci_core_vcn.lab_vcn.id
  enabled        = true

  freeform_tags = local.network_tags
  defined_tags  = local.defined_tags

  lifecycle {
    ignore_changes = [defined_tags["Oracle-Tags.CreatedBy"], defined_tags["Oracle-Tags.CreatedOn"]]
  }
}

# NAT Gateway (saída para a internet da Subnet Privada)
resource "oci_core_nat_gateway" "lab_natgw" {
  compartment_id = var.compartment_ocid
  display_name   = "lab-natgw"
  vcn_id         = oci_core_vcn.lab_vcn.id

  freeform_tags = local.network_tags
  defined_tags  = local.defined_tags

  lifecycle {
    ignore_changes = [defined_tags["Oracle-Tags.CreatedBy"], defined_tags["Oracle-Tags.CreatedOn"]]
  }
}

# ------------------------------------------------------------------------------
# ROUTE TABLES
# ------------------------------------------------------------------------------

# Tabela de Roteamento Pública (saída/entrada via Internet Gateway)
resource "oci_core_route_table" "public_rt" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.lab_vcn.id
  display_name   = "lab-public-rt"

  route_rules {
    destination       = "0.0.0.0/0"
    destination_type  = "CIDR_BLOCK"
    network_entity_id = oci_core_internet_gateway.lab_igw.id
  }

  freeform_tags = local.network_tags
  defined_tags  = local.defined_tags

  lifecycle {
    ignore_changes = [defined_tags["Oracle-Tags.CreatedBy"], defined_tags["Oracle-Tags.CreatedOn"]]
  }
}

# Tabela de Roteamento Privada (saída via NAT Gateway)
resource "oci_core_route_table" "private_rt" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.lab_vcn.id
  display_name   = "lab-private-rt"

  route_rules {
    destination       = "0.0.0.0/0"
    destination_type  = "CIDR_BLOCK"
    network_entity_id = oci_core_nat_gateway.lab_natgw.id
  }

  freeform_tags = local.network_tags
  defined_tags  = local.defined_tags

  lifecycle {
    ignore_changes = [defined_tags["Oracle-Tags.CreatedBy"], defined_tags["Oracle-Tags.CreatedOn"]]
  }
}

# ------------------------------------------------------------------------------
# SECURITY LISTS (FIREWALL)
# ------------------------------------------------------------------------------

# Firewall da Subnet Pública (jump server / Bastion)
resource "oci_core_security_list" "public_sl" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.lab_vcn.id
  display_name   = "lab-public-sl"

  egress_security_rules {
    destination = "0.0.0.0/0"
    protocol    = "all"
    stateless   = false
  }

  # SSH (porta 22) para o Bastion, somente a partir de var.bastion_allowed_cidr
  ingress_security_rules {
    protocol  = "6" # TCP
    source    = var.bastion_allowed_cidr
    stateless = false

    tcp_options {
      min = 22
      max = 22
    }
  }

  ingress_security_rules {
    protocol  = "1" # ICMP Ping
    source    = "0.0.0.0/0"
    stateless = false
  }

  freeform_tags = local.network_tags
  defined_tags  = local.defined_tags

  lifecycle {
    ignore_changes = [defined_tags["Oracle-Tags.CreatedBy"], defined_tags["Oracle-Tags.CreatedOn"]]
  }
}

# Firewall da Subnet Privada (VMs internas, ex.: nós K8s; sem entrada da internet)
resource "oci_core_security_list" "private_sl" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.lab_vcn.id
  display_name   = "lab-private-sl"

  egress_security_rules {
    destination = "0.0.0.0/0"
    protocol    = "all"
    stateless   = false
  }

  # Ingress Interno: Comunicação TOTAL entre todas as VMs na VCN (10.0.0.0/16)
  ingress_security_rules {
    protocol  = "all"
    source    = "10.0.0.0/16"
    stateless = false
  }

  freeform_tags = local.network_tags
  defined_tags  = local.defined_tags

  lifecycle {
    ignore_changes = [defined_tags["Oracle-Tags.CreatedBy"], defined_tags["Oracle-Tags.CreatedOn"]]
  }
}

# ------------------------------------------------------------------------------
# SUBNETS
# ------------------------------------------------------------------------------

# Subnet Pública (jump server / Bastion)
resource "oci_core_subnet" "public_subnet" {
  cidr_block        = "10.0.1.0/24"
  compartment_id    = var.compartment_ocid
  vcn_id            = oci_core_vcn.lab_vcn.id
  display_name      = "lab-public-subnet"
  dns_label         = "public"
  security_list_ids = [oci_core_security_list.public_sl.id]
  route_table_id    = oci_core_route_table.public_rt.id

  freeform_tags = merge(local.network_tags, { Tier = "public" })
  defined_tags  = local.defined_tags

  lifecycle {
    ignore_changes = [defined_tags["Oracle-Tags.CreatedBy"], defined_tags["Oracle-Tags.CreatedOn"]]
  }
}

# Subnet Privada (VMs internas: control plane e workers do K8s)
resource "oci_core_subnet" "private_subnet" {
  cidr_block                 = "10.0.2.0/24"
  compartment_id             = var.compartment_ocid
  vcn_id                     = oci_core_vcn.lab_vcn.id
  display_name               = "lab-private-subnet"
  dns_label                  = "private"
  prohibit_public_ip_on_vnic = true # Garante que NENHUMA VM nesta subnet receba IP Público!
  security_list_ids          = [oci_core_security_list.private_sl.id]
  route_table_id             = oci_core_route_table.private_rt.id

  freeform_tags = merge(local.network_tags, { Tier = "private" })
  defined_tags  = local.defined_tags

  lifecycle {
    ignore_changes = [defined_tags["Oracle-Tags.CreatedBy"], defined_tags["Oracle-Tags.CreatedOn"]]
  }
}
