# Contrato com a main-stack: ela lê estes outputs via terraform_remote_state.
# Renomear ou remover um output aqui quebra a main-stack.

output "vcn_id" {
  description = "OCID da VCN lab-vcn-<região>"
  value       = oci_core_vcn.lab_vcn.id
}

output "vcn_cidr" {
  description = "CIDR da VCN"
  value       = oci_core_vcn.lab_vcn.cidr_block
}

output "public_subnet_id" {
  description = "OCID da sub-rede pública do Bastion"
  value       = oci_core_subnet.public_subnet.id
}

output "public_subnet_cidr" {
  description = "CIDR da sub-rede pública do Bastion"
  value       = oci_core_subnet.public_subnet.cidr_block
}

output "private_subnet_id" {
  description = "OCID da sub-rede privada dos nós Kubernetes"
  value       = oci_core_subnet.private_subnet.id
}

output "private_subnet_cidr" {
  description = "CIDR da sub-rede privada dos nós Kubernetes"
  value       = oci_core_subnet.private_subnet.cidr_block
}
