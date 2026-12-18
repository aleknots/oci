# OCI Compartment and Authentication
variable "tenancy_ocid" {
  type        = string
  description = "OCID da Tenancy na OCI"
}

variable "user_ocid" {
  type        = string
  description = "OCID do Usuário na OCI (ex.: svc_terraform)"
}

variable "fingerprint" {
  type        = string
  description = "Fingerprint da Chave de API RSA da OCI"
}

variable "private_key_path" {
  type        = string
  description = "Caminho para a chave privada da API da OCI"
}

variable "compartment_ocid" {
  type        = string
  description = "OCID do Compartimento na OCI"
}

variable "region" {
  type        = string
  description = "Região da OCI"
  default     = "us-ashburn-1"
}

variable "ssh_public_key_path" {
  type        = string
  description = "Caminho para a chave pública OpenSSH de acesso às instâncias Linux"
  default     = "~/.ssh/id_rsa.pub"
}

variable "bucket_name" {
  type        = string
  description = "Bucket do state (remote-backend-stack), de onde esta stack lê os outputs da network-stack"
  default     = "iac-tfstate-bucket"
}

# AD dos nós ARM (Ampere A1). Contorna "Out of host capacity" (falta de capacidade em um AD).
variable "k8s_availability_domain" {
  type        = number
  description = "AD dos nós K8s: 1, 2 ou 3 fixa o AD; 0 = automático (ADs que oferecem o shape, com rodízio no retry da pipeline). Mudar não recria nós já existentes."
  default     = 0

  validation {
    condition     = contains([0, 1, 2, 3], var.k8s_availability_domain)
    error_message = "k8s_availability_domain deve ser 0 (automático), 1, 2 ou 3."
  }
}

variable "k8s_ad_offset" {
  type        = number
  description = "Uso interno da pipeline: número da tentativa do apply, para girar entre os ADs quando k8s_availability_domain = 0."
  default     = 0

  validation {
    condition     = var.k8s_ad_offset >= 0 && floor(var.k8s_ad_offset) == var.k8s_ad_offset
    error_message = "k8s_ad_offset deve ser um inteiro >= 0."
  }
}

# Sistema operacional: Oracle Linux (o bootstrap do Kubernetes usa dnf)
variable "os_version" {
  type        = string
  description = "Versão do Oracle Linux"
  default     = "9"
}

# Kubernetes instalado automaticamente via cloud-init
variable "cluster_mode" {
  type        = string
  description = "kind = 1 VM com Docker e um cluster kind (1 control plane + kind_worker_count workers em containers); kubeadm = um nó Kubernetes por VM (srv-k8s-<região>-01 + worker_count VMs)."
  default     = "kind"

  validation {
    condition     = contains(["kind", "kubeadm"], var.cluster_mode)
    error_message = "cluster_mode deve ser kind ou kubeadm."
  }
}

variable "kind_worker_count" {
  type        = number
  description = "Modo kind: quantidade de workers (containers) no cluster kind, todos na mesma VM."
  default     = 2

  validation {
    condition     = var.kind_worker_count >= 0 && var.kind_worker_count <= 5
    error_message = "kind_worker_count deve estar entre 0 e 5 (todos dividem as 2 OCPUs da VM)."
  }
}

variable "kind_version" {
  type        = string
  description = "Modo kind: versão do kind (https://github.com/kubernetes-sigs/kind/releases)."
  default     = "v0.33.0"
}

variable "kind_host_mounts" {
  type        = list(string)
  description = "Modo kind: diretórios da VM montados (mesmo caminho) em todos os workers, para volumes hostPath persistentes (ex.: docker-mailserver, backstage)."
  default     = ["/var/lib/docker-mailserver", "/mnt/data"]

  validation {
    condition     = alltrue([for d in var.kind_host_mounts : can(regex("^/[A-Za-z0-9._/-]+$", d))])
    error_message = "Use caminhos absolutos sem espaços (ex.: /mnt/data)."
  }
}

variable "kind_node_image" {
  type        = string
  description = "Modo kind: imagem dos nós (ex.: kindest/node:v1.36.0). Vazio = imagem padrão da versão do kind."
  default     = ""
}

variable "install_kubernetes" {
  type        = bool
  description = "Instala e inicializa o Kubernetes nos nós na criação das VMs. Com false, as VMs sobem limpas."
  default     = true
}

variable "kubernetes_version" {
  type        = string
  description = "Modo kubeadm: versão MENOR do Kubernetes (repositório pkgs.k8s.io), ex.: 1.37"
  default     = "1.37"

  validation {
    condition     = can(regex("^1\\.[0-9]+$", var.kubernetes_version))
    error_message = "Use o formato 1.NN (ex.: 1.37)."
  }
}

variable "pod_network_cidr" {
  type        = string
  description = "Rede dos pods. Mantenha 10.244.0.0/16: é a rede padrão do manifesto do Flannel."
  default     = "10.244.0.0/16"
}

# Nó único público: sem Bastion separado. O srv-k8s-<região>-01 vai para a sub-rede pública,
# com IP público (SSH só de bastion_allowed_cidr), e faz também o papel de Bastion.
# Útil em regiões sem E2.1.Micro (ex.: eu-madrid-3), para o nó ficar com o A1 inteiro (2 OCPUs / 12 GB).
variable "single_public_node" {
  type        = bool
  description = "true: não cria o Bastion; o srv-k8s-<região>-01 fica na sub-rede pública com IP público e serve de Bastion"
  default     = false
}

# Bastion Host. Padrão: AMD Micro Always Free (E2.1.Micro). Regiões novas, como eu-madrid-3,
# não têm o E2.1.Micro: use VM.Standard.A1.Flex (1 OCPU / 6 GB), que conta no limite A1 do Always Free.
variable "bastion_shape" {
  type        = string
  description = "Shape para o Bastion Host: VM.Standard.E2.1.Micro (padrão) ou VM.Standard.A1.Flex onde não houver o Micro"
  default     = "VM.Standard.E2.1.Micro"
}

variable "bastion_ocpus" {
  type        = number
  description = "OCPUs do Bastion quando o shape for Flex (ex.: A1.Flex). Ignorado no E2.1.Micro"
  default     = 1
}

variable "bastion_memory_in_gbs" {
  type        = number
  description = "Memória em GB do Bastion quando o shape for Flex. Ignorado no E2.1.Micro"
  default     = 6
}

# ------------------------------------------------------------------------------
# Cluster Kubernetes (ARM Ampere A1)
# Limite ATUAL do Always Free para Ampere A1: 2 OCPUs e 12 GB no total, em até 2 instâncias
# (1.500 OCPU-horas e 9.000 GB-horas por mês). Padrão: 1 VM com tudo, srv-k8s-<região>-01 2 OCPUs / 12 GB.
# Modo kubeadm com 2 VMs: master 1/6 + worker_count = 1 com 1/6.
# Fonte: https://docs.oracle.com/en-us/iaas/Content/FreeTier/freetier_topic-Always_Free_Resources.htm
# ------------------------------------------------------------------------------
variable "instance_shape" {
  type        = string
  description = "Shape para os Nós do Cluster K8s (ARM Ampere A1 Flex)"
  default     = "VM.Standard.A1.Flex"
}

variable "master_ocpus" {
  type        = number
  description = "OCPUs da VM srv-k8s-<região>-01 (no modo kind, roda o cluster inteiro)"
  default     = 2
}

variable "master_memory_in_gbs" {
  type        = number
  description = "Memória RAM em GB da VM srv-k8s-<região>-01"
  default     = 12
}

variable "worker_count" {
  type        = number
  description = "Modo kubeadm: quantidade de VMs worker (no modo kind deve ser 0)"
  default     = 0

  validation {
    condition     = var.worker_count >= 0 && var.worker_count <= 8
    error_message = "worker_count deve estar entre 0 e 8 (os workers usam os IPs .12 a .19 da sub-rede privada)."
  }
}

variable "worker_ocpus" {
  type        = number
  description = "OCPUs para cada Nó Worker"
  default     = 1
}

variable "worker_memory_in_gbs" {
  type        = number
  description = "Memória RAM em GB para cada Nó Worker"
  default     = 6
}

variable "boot_volume_size_in_gbs" {
  type        = string
  description = "Tamanho do volume de boot em GB (Always Free: 200 GB no total somando todos os boot volumes)"
  default     = "50"
}

variable "enforce_always_free" {
  type        = bool
  description = "Quando true, o plan FALHA se a soma dos nós ARM passar do Always Free (2 OCPUs, 12 GB, 2 instâncias). Defina false apenas em conta Pay As You Go, ciente de que o excedente é cobrado."
  default     = true
}

# ------------------------------------------------------------------------------
# Tags (aplicadas em todos os recursos; veja tags.tf)
# ------------------------------------------------------------------------------
variable "project" {
  type        = string
  description = "Tag Project: nome do projeto"
  default     = "k8s-lab"
}

variable "environment" {
  type        = string
  description = "Tag Environment: lab, dev, staging ou prod"
  default     = "lab"

  validation {
    condition     = contains(["lab", "dev", "staging", "prod"], var.environment)
    error_message = "environment deve ser lab, dev, staging ou prod."
  }
}

variable "owner" {
  type        = string
  description = "Tag Owner: responsável pelos recursos (usuário do GitHub, time ou e-mail corporativo)"
  default     = "unassigned"
}

variable "cost_center" {
  type        = string
  description = "Tag CostCenter: centro de custo para rateio (Cost Analysis agrupa por tag)"
  default     = "always-free"
}

variable "repository" {
  type        = string
  description = "Tag Repository: repositório de origem (na pipeline: owner/repo do GitHub). Vazio = tag omitida."
  default     = ""
}

variable "extra_tags" {
  type        = map(string)
  description = "Freeform tags adicionais, somadas às padrão (ex.: { Team = \"sre\" })"
  default     = {}

  validation {
    condition     = alltrue([for k in keys(var.extra_tags) : can(regex("^[A-Za-z0-9_-]{1,100}$", k))])
    error_message = "Chaves de tag: até 100 caracteres, só letras, números, _ e - (sem espaço nem ponto)."
  }
}

variable "defined_tags" {
  type        = map(string)
  description = "Defined tags opcionais no formato { \"Namespace.Chave\" = \"valor\" }. O Tag Namespace precisa existir antes na tenancy."
  default     = {}

  validation {
    condition     = alltrue([for k in keys(var.defined_tags) : can(regex("^[^.]+\\.[^.]+$", k))])
    error_message = "Use o formato \"Namespace.Chave\" (ex.: \"Operations.CostCenter\")."
  }
}

# OCI Resource Scheduler Configuration
variable "enable_resource_scheduler" {
  type        = bool
  description = "Habilita os agendamentos automáticos de Inicialização / Parada via OCI Resource Scheduler."
  default     = true
}

variable "create_scheduler_policy" {
  type        = bool
  description = "Cria via Terraform a política que autoriza os agendamentos a ligar/desligar as VMs. Exige que o grupo do Terraform tenha 'manage policies' (privilégio alto). Com false (padrão), crie a política manualmente usando o output scheduler_policy_statements."
  default     = false
}

variable "scheduler_time_zone" {
  type        = string
  description = "Fuso horário para o OCI Resource Scheduler (Padrão: America/Sao_Paulo)"
  default     = "America/Sao_Paulo"
}

variable "scheduler_start_cron" {
  type        = string
  description = "Expressão CRON para ligar as instâncias diariamente (Padrão: 08:30 BRT)"
  default     = "30 8 * * *"
}

variable "scheduler_stop_cron" {
  type        = string
  description = "Expressão CRON para desligar as instâncias diariamente (Padrão: 18:30 BRT)"
  default     = "30 18 * * *"
}
