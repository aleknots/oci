# Contrato com a main-stack: ela lê estes outputs via terraform_remote_state.
# Renomear ou remover um output aqui quebra a main-stack.

output "vcn_id" {
  description = "OCID da VCN k8s-vcn"
  value       = oci_core_vcn.k8s_vcn.id
}

output "vcn_cidr" {
  description = "CIDR da VCN"
  value       = oci_core_vcn.k8s_vcn.cidr_block
}

output "bastion_subnet_id" {
  description = "OCID da sub-rede pública do Bastion"
  value       = oci_core_subnet.bastion_subnet.id
}

output "bastion_subnet_cidr" {
  description = "CIDR da sub-rede pública do Bastion"
  value       = oci_core_subnet.bastion_subnet.cidr_block
}

output "k8s_private_subnet_id" {
  description = "OCID da sub-rede privada dos nós Kubernetes"
  value       = oci_core_subnet.k8s_private_subnet.id
}

output "k8s_private_subnet_cidr" {
  description = "CIDR da sub-rede privada dos nós Kubernetes"
  value       = oci_core_subnet.k8s_private_subnet.cidr_block
}
