# Ponto de entrada SSH: o Bastion ou, com single_public_node, o próprio srv-k8s-<região>-01
locals {
  ssh_entry_ip  = try(oci_core_instance.srv_bst_01[0].public_ip, oci_core_instance.srv_k8s_01.public_ip)
  ssh_to_master = var.single_public_node ? "ssh opc@${local.ssh_entry_ip}" : "ssh -J opc@${local.ssh_entry_ip} opc@${local.master_ip}"
}

output "bastion_public_ip" {
  description = "IP público de entrada SSH: o Bastion (srv-bst-<região>-01) ou, no nó único público, o srv-k8s-<região>-01"
  value       = local.ssh_entry_ip
}

output "bastion_ssh" {
  description = "Comando SSH para o ponto de entrada (Bastion ou nó único público)"
  value       = "ssh opc@${local.ssh_entry_ip}"
}

output "master_private_ip" {
  description = "Private IP address of the Master Node (srv-k8s-<região>-01)"
  value       = oci_core_instance.srv_k8s_01.create_vnic_details[0].private_ip
}

output "worker_private_ips" {
  description = "Private IP addresses of the Worker Nodes (srv-k8s-<região>-02...)"
  value       = oci_core_instance.srv_k8s_worker[*].create_vnic_details[0].private_ip
}

output "ssh_master_via_bastion" {
  description = "SSH ProxyJump connection command for the Private Master Node (srv-k8s-<região>-01)"
  value       = local.ssh_to_master
}

output "ssh_workers_via_bastion" {
  description = "SSH ProxyJump connection commands for the Private Worker Nodes (srv-k8s-<região>-02...)"
  value = [
    for instance in oci_core_instance.srv_k8s_worker :
    "ssh -J opc@${local.ssh_entry_ip} opc@${instance.create_vnic_details[0].private_ip}"
  ]
}

output "cluster_mode" {
  description = "Como o Kubernetes roda: kind (cluster em containers dentro de srv-k8s-<região>-01) ou kubeadm (um nó por VM)"
  value       = var.cluster_mode == "kind" ? "kind: 1 control plane + ${var.kind_worker_count} worker(s) em containers dentro de ${local.master_name}" : "kubeadm: ${local.master_name} + ${var.worker_count} worker(s) em VMs"
}

output "kubeadm_init_command" {
  description = "Command to initialize the cluster on the Master Node (srv-k8s-<região>-01)"
  value       = var.install_kubernetes ? "Já executado automaticamente pelo cloud-init (veja kubernetes_status_command)" : (var.cluster_mode == "kind" ? "kind create cluster (instale Docker e kind antes)" : "sudo kubeadm init --apiserver-advertise-address=${local.master_ip} --pod-network-cidr=${var.pod_network_cidr}")
}

output "resource_scheduler_start_schedule_id" {
  description = "OCID of the OCI Resource Scheduler Start Schedule"
  value       = var.enable_resource_scheduler ? oci_resource_scheduler_schedule.start_instances_schedule[0].id : null
}

output "resource_scheduler_stop_schedule_id" {
  description = "OCID of the OCI Resource Scheduler Stop Schedule"
  value       = var.enable_resource_scheduler ? oci_resource_scheduler_schedule.stop_instances_schedule[0].id : null
}


output "scheduler_policy_statements" {
  description = "Statements da política do Resource Scheduler. Se create_scheduler_policy = false, crie uma política com estes statements no Console (Identity & Security > Policies)."
  value       = local.scheduler_policy_statements
}

output "always_free_usage" {
  description = "Resumo do consumo Ampere A1 e de boot volumes frente ao Always Free"
  value       = "A1: ${local.a1_instance_count}/2 instâncias, ${local.a1_total_ocpus}/2 OCPUs, ${local.a1_total_memory}/12 GB | boot volumes: ${local.total_boot_gbs}/200 GB"
}

output "kubernetes_status_command" {
  description = "Acompanha a instalação do Kubernetes (leva ~10 min após o apply) e lista os nós"
  value       = "${local.ssh_to_master} 'sudo tail -n 20 /var/log/k8s-bootstrap.log; kubectl get nodes -o wide'"
}

output "kubectl_tunnel_command" {
  description = "Túnel para usar kubectl no seu computador (deixe aberto e use o kubeconfig copiado do master)"
  # kind e kubeadm publicam a API em <master_ip>:6443 (ex.: 10.10.2.11 em Ashburn, 10.20.2.11 em Madrid)
  value = "ssh -N -L 6443:${local.master_ip}:6443 opc@${local.ssh_entry_ip}"
}
