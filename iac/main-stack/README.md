# ☸️ Stack 3: Cluster Kubernetes privado + Bastion (Oracle Linux 9)

Cria um **Bastion Host** e **2 nós ARM** na rede da [network-stack](../network-stack/README.md) e instala o **Kubernetes** automaticamente, tudo dentro do **Always Free**. Esta stack não cria rede: lê os IDs da VCN e das sub-redes do state da network-stack (`terraform_remote_state`).

| Hostname | Função | Shape | OCPUs | RAM | Sub-rede | IP |
| :--- | :--- | :--- | :-: | :-: | :--- | :--- |
| `srv-bst-01` | Bastion (jump box) | `VM.Standard.E2.1.Micro` (AMD) | 1/8 | 1 GB | pública | `10.0.1.5` + IP público |
| `srv-k8s-01` | Control plane | `VM.Standard.A1.Flex` (ARM) | 1 | 6 GB | privada | `10.0.2.11` |
| `srv-k8s-02` | Worker | `VM.Standard.A1.Flex` (ARM) | 1 | 6 GB | privada | `10.0.2.12` |
| **Total ARM** | | | **2** | **12 GB** | | limite Always Free |

## Arquivos

| Arquivo | Conteúdo |
| :--- | :--- |
| `provider.tf` | versões (Terraform ≥ 1.12, `oracle/oci ~> 9.11`) e backend `oci` |
| `network.tf` | lê os outputs da network-stack (VCN e sub-redes) via `terraform_remote_state` |
| `main.tf` | escolha de AD e imagem, as 3 VMs e a trava do Always Free |
| `templates/k8s-node.sh.tftpl` | script do cloud-init que instala containerd + kubeadm e cria o cluster |
| `scheduler.tf` | agendamentos liga/desliga e a política opcional |
| `tags.tf` | tags padrão (freeform) aplicadas em todos os recursos e defined tags opcionais |
| `variables.tf` / `outputs.tf` | parâmetros e saídas |

## Como o Kubernetes é instalado

Na criação de cada nó, o cloud-init executa `templates/k8s-node.sh.tftpl`:

1. Prepara o Oracle Linux: desliga firewalld (o firewall fica nas Security Lists da OCI), SELinux permissivo, módulos e sysctl de rede.
2. Instala **containerd** (repositório Docker) com cgroup systemd.
3. Instala **kubeadm, kubelet e kubectl** do repositório oficial `pkgs.k8s.io` (versão em `kubernetes_version`).
4. No **control plane**: `kubeadm init` com um token gerado pelo Terraform, kubeconfig para o usuário `opc` e rede **Flannel**.
5. No **worker**: espera a API responder em `10.0.2.11:6443` e faz `kubeadm join` com o mesmo token.

Log em cada nó: `/var/log/k8s-bootstrap.log`. Concluído quando existe `/var/lib/k8s-bootstrap.done`.

> Simplificações de lab: o join dispensa a verificação da CA (`--discovery-token-unsafe-skip-ca-verification`) por ser rede privada, e o token não expira. Em produção, use `--discovery-token-ca-cert-hash` e tokens com validade.

O script roda **só na criação**. Mudar o script, a versão do Kubernetes ou a chave SSH não recria as VMs (`ignore_changes`); para aplicar, destrua e crie de novo a main-stack.

## Variáveis principais

| Variável | Padrão | Observação |
| :--- | :--- | :--- |
| `master_ocpus` / `master_memory_in_gbs` | `1` / `6` | control plane |
| `worker_count` | `1` | 0 a 8 |
| `worker_ocpus` / `worker_memory_in_gbs` | `1` / `6` | por worker |
| `k8s_availability_domain` | `0` | AD dos nós ARM: `1`/`2`/`3` fixo; `0` automático com rodízio no retry. Na pipeline: variable `K8S_AD`. Mudar não recria nós existentes |
| `enforce_always_free` | `true` | o plan falha acima de 2 OCPUs / 12 GB / 2 VMs ARM ou 200 GB de boot |
| `boot_volume_size_in_gbs` | `50` | por VM (mínimo da OCI: 47) |
| `install_kubernetes` | `true` | `false` sobe as VMs limpas, para instalar o Kubernetes à mão |
| `kubernetes_version` | `1.37` | versão menor do repositório `pkgs.k8s.io` |
| `bucket_name` | `iac-tfstate-bucket` | bucket de onde lê o state da network-stack (o SSH do Bastion é liberado na network-stack) |
| `enable_resource_scheduler` | `true` | agendamento liga/desliga |
| `scheduler_start_cron` / `scheduler_stop_cron` | `30 8 * * *` / `30 18 * * *` | horário em `scheduler_time_zone` |
| `create_scheduler_policy` | `false` | `true` cria uma política restrita aos 2 agendamentos (exige `manage policies` para o grupo) |
| `project` / `environment` / `owner` / `cost_center` | `k8s-lab` / `lab` / `unassigned` / `always-free` | tags padrão; na pipeline: variables `TAG_*` (o `owner` vira o dono do repositório) |
| `repository` | `""` | tag `Repository`; a pipeline preenche com `owner/repo` |
| `extra_tags` | `{}` | freeform tags adicionais; na pipeline: variable `TAG_EXTRA` (JSON) |
| `defined_tags` | `{}` | defined tags; na pipeline: variable `TAG_DEFINED` (JSON `{"Namespace.Chave":"valor"}`); exige Tag Namespace criado antes ([guia, passo 3.4](../../docs/00-do-zero.md#34-tags)) |

> 1 nó só, com 2 OCPUs / 12 GB (o control plane também roda pods)? `worker_count = 0`, `master_ocpus = 2`, `master_memory_in_gbs = 12` e, no master, `kubectl taint nodes srv-k8s-01 node-role.kubernetes.io/control-plane-`.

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
| `kubeadm_init_command` | comando manual (só quando `install_kubernetes = false`) |
| `scheduler_policy_statements` | statements restritos aos agendamentos criados |
| `always_free_usage` | resumo do consumo frente ao Always Free |

Uso dos outputs: [guia do zero, passo 7](../../docs/00-do-zero.md#passo-7-entrar-no-cluster).
