# ☸️ Stack 3: Cluster Kubernetes privado + Bastion (Oracle Linux 9)

Cria um **Bastion Host** e **1 VM ARM** na rede da [network-stack](../network-stack/README.md) e instala o **Kubernetes** automaticamente, tudo dentro do **Always Free**. Esta stack não cria rede: lê os IDs da VCN e das sub-redes do state da network-stack (`terraform_remote_state`).

| Hostname | Função | Shape | OCPUs | RAM | Sub-rede | IP |
| :--- | :--- | :--- | :-: | :-: | :--- | :--- |
| `srv-bst-iad-01` | Bastion (jump box) | `VM.Standard.E2.1.Micro` (AMD) | 1/8 | 1 GB | pública | `10.10.1.5` + IP público |
| `srv-k8s-iad-01` | cluster Kubernetes (kind) | `VM.Standard.A1.Flex` (ARM) | 2 | 12 GB | privada | `10.10.2.11` |
| **Total ARM** | | | **2** | **12 GB** | | limite Always Free |

## Dois modos (`cluster_mode`)

| | `kind` (padrão) | `kubeadm` |
| :--- | :--- | :--- |
| VMs ARM | 1 (`srv-k8s-iad-01`, 2 OCPUs / 12 GB) | `srv-k8s-iad-01` + `worker_count` VMs (ex.: 1/6 + 1/6) |
| Nós do Kubernetes | containers do **kind** na mesma VM: `lab-control-plane` + `kind_worker_count` workers (padrão 2, label `node-group=apps`) | um nó por VM |
| Bom para | simular master/workers, node groups, KEDA e Karpenter (KWOK) com uma VM só | ver o Kubernetes instalado "na mão" em VMs separadas (estilo CKA) |
| API | `10.10.2.11:6443` (porta publicada pelo kind no IP privado da VM) | `10.10.2.11:6443` |

No modo kind, os workers são containers que dividem as mesmas 2 OCPUs: ótimo para estudar scheduling e autoscaling, não para carga pesada. Guia de autoscaling: [docs/01-keda-karpenter.md](../../docs/01-keda-karpenter.md).

## Arquivos

| Arquivo | Conteúdo |
| :--- | :--- |
| `provider.tf` | versões (Terraform ≥ 1.12, `oracle/oci ~> 9.11`) e backend `oci` |
| `network.tf` | lê os outputs da network-stack (VCN e sub-redes) via `terraform_remote_state` |
| `main.tf` | escolha de AD e imagem, as VMs e a trava do Always Free |
| `templates/kind-node.sh.tftpl` | cloud-init do modo kind: Docker, kind, kubectl, helm e o cluster |
| `templates/k8s-node.sh.tftpl` | cloud-init do modo kubeadm: containerd, kubeadm e Flannel |
| `scheduler.tf` | agendamentos liga/desliga e a política opcional |
| `tags.tf` | tags padrão (freeform) aplicadas em todos os recursos e defined tags opcionais |
| `variables.tf` / `outputs.tf` | parâmetros e saídas |

## Como o Kubernetes é instalado

**Modo kind** (`templates/kind-node.sh.tftpl`, na criação de `srv-k8s-iad-01`):

1. Desliga firewalld (o firewall fica nas Security Lists da OCI), SELinux permissivo e aumenta os limites de inotify (exigência do kind com vários nós).
2. Instala **Docker** (repositório oficial) e coloca o `opc` no grupo `docker`.
3. Instala **kind** (`kind_version`), **kubectl** (última estável) e **helm**.
4. Cria o cluster `lab` com 1 control plane + `kind_worker_count` workers, API em `10.10.2.11:6443` e os diretórios de `kind_host_mounts` montados nos workers; kubeconfig em `/home/opc/.kube/config`.

**Modo kubeadm** (`templates/k8s-node.sh.tftpl`, em cada VM):

1. Prepara o Oracle Linux: firewalld desligado, SELinux permissivo, módulos e sysctl de rede.
2. Instala **containerd** (repositório Docker) com cgroup systemd e **kubeadm, kubelet, kubectl** de `pkgs.k8s.io` (`kubernetes_version`).
3. No **control plane**: `kubeadm init` com um token gerado pelo Terraform e rede **Flannel**. No **worker**: espera a API em `10.10.2.11:6443` e faz `kubeadm join`.

> Simplificações de lab (kubeadm): o join dispensa a verificação da CA e o token não expira. Em produção, use `--discovery-token-ca-cert-hash` e tokens com validade.

Log: `/var/log/k8s-bootstrap.log`. Concluído quando existe `/var/lib/k8s-bootstrap.done`.

O script roda **só na criação**. Mudar o modo, o script, a versão ou a chave SSH não recria as VMs (`ignore_changes`); para aplicar, destrua e crie de novo a main-stack (a rede continua).

## Variáveis principais

| Variável | Padrão | Observação |
| :--- | :--- | :--- |
| `cluster_mode` | `kind` | `kind` (1 VM, nós em containers) ou `kubeadm` (um nó por VM) |
| `kind_worker_count` | `2` | workers do kind (0 a 5), todos dentro de `srv-k8s-iad-01` |
| `kind_version` / `kind_node_image` | `v0.33.0` / `""` | versão do kind; imagem dos nós (vazio = padrão da versão) |
| `kind_host_mounts` | `["/var/lib/docker-mailserver", "/mnt/data"]` | diretórios da VM montados nos workers: `hostPath` persistente entre recriações do cluster kind |
| `master_ocpus` / `master_memory_in_gbs` | `2` / `12` | VM `srv-k8s-iad-01` |
| `worker_count` | `0` | só kubeadm: VMs worker (0 a 8). Para 2 VMs: master `1`/`6` e `worker_count = 1` |
| `worker_ocpus` / `worker_memory_in_gbs` | `1` / `6` | só kubeadm: por worker |
| `k8s_availability_domain` | `0` | AD dos nós ARM: `1`/`2`/`3` fixo; `0` automático: a pipeline consulta a capacidade ARM de cada AD (`iac/scripts/check-arm-capacity.py`) e usa um AD livre. Na pipeline: variable `K8S_AD`. Mudar não recria nós existentes |
| `enforce_always_free` | `true` | o plan falha acima de 2 OCPUs / 12 GB / 2 VMs ARM ou 200 GB de boot |
| `boot_volume_size_in_gbs` | `50` | por VM (mínimo da OCI: 47) |
| `install_kubernetes` | `true` | `false` sobe as VMs limpas, para instalar o Kubernetes à mão |
| `kubernetes_version` | `1.37` | só kubeadm: versão menor do repositório `pkgs.k8s.io` |
| `bucket_name` | `iac-tfstate-bucket` | bucket de onde lê o state da network-stack (o SSH do Bastion é liberado na network-stack) |
| `enable_resource_scheduler` | `true` | agendamento liga/desliga |
| `scheduler_start_cron` / `scheduler_stop_cron` | `30 8 * * *` / `30 18 * * *` | horário em `scheduler_time_zone` |
| `create_scheduler_policy` | `false` | `true` cria uma política restrita aos 2 agendamentos (exige `manage policies` para o grupo) |
| `project` / `environment` / `owner` / `cost_center` | `k8s-lab` / `lab` / `unassigned` / `always-free` | tags padrão; na pipeline: variables `TAG_*` (o `owner` vira o dono do repositório) |
| `repository` | `""` | tag `Repository`; a pipeline preenche com `owner/repo` |
| `extra_tags` | `{}` | freeform tags adicionais; na pipeline: variable `TAG_EXTRA` (JSON) |
| `defined_tags` | `{}` | defined tags; na pipeline: variable `TAG_DEFINED` (JSON `{"Namespace.Chave":"valor"}`); exige Tag Namespace criado antes ([guia, passo 3.4](../../docs/00-do-zero.md#34-tags)) |

> Modo kubeadm com uma VM só (2 OCPUs / 12 GB)? `cluster_mode = "kubeadm"`, `worker_count = 0` e, no master, `kubectl taint nodes srv-k8s-iad-01 node-role.kubernetes.io/control-plane-` para os pods rodarem nele.

Para mudar um valor na pipeline, altere o `default` em `variables.tf`, faça push e rode `main-stack` + `apply`.

## Executar

Só pela pipeline, depois da `remote-backend-stack` e da `network-stack`: [guia do zero, passo 6](../../docs/00-do-zero.md#passo-6-rodar-a-pipeline).

**Run workflow** → `stack = iac/main-stack` → `plan` (confira) → `apply`. Sem a rede aplicada, o plan para com a mensagem "A rede ainda não existe".

Destroy: marque **destroy** e digite `iac/main-stack` em *confirm*. A rede continua; para apagá-la, destrua depois a `network-stack`.

## Outputs

| Output | Conteúdo |
| :--- | :--- |
| `bastion_public_ip`, `bastion_ssh` | IP e comando SSH do Bastion |
| `master_private_ip`, `worker_private_ips` | IPs privados |
| `ssh_master_via_bastion`, `ssh_workers_via_bastion` | comandos ProxyJump |
| `kubernetes_status_command` | log da instalação + `kubectl get nodes` |
| `kubectl_tunnel_command` | túnel para usar kubectl/Freelens no seu computador |
| `cluster_mode` | resumo de como o cluster roda |
| `kubeadm_init_command` | comando manual (só quando `install_kubernetes = false`) |
| `scheduler_policy_statements` | statements restritos aos agendamentos criados |
| `always_free_usage` | resumo do consumo frente ao Always Free |

Uso dos outputs: [guia do zero, passo 7](../../docs/00-do-zero.md#passo-7-entrar-no-cluster).
