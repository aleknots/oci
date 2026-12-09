# 🌐 Stack 2: Rede (VCN)

Cria a rede onde ficam o Bastion e o cluster. Tudo Always Free (VCN, gateways e sub-redes não têm custo).

| Recurso | Nome | Detalhe |
| :--- | :--- | :--- |
| VCN | `lab-vcn` | `10.0.0.0/16` |
| Internet Gateway | `lab-igw` | entrada/saída da sub-rede pública |
| NAT Gateway | `lab-natgw` | saída para a internet da sub-rede privada (pacotes, imagens) |
| Route tables | `lab-public-rt` / `lab-private-rt` | pública → IGW; privada → NAT |
| Security list | `lab-public-sl` | SSH (22) só de `bastion_allowed_cidr`, ping liberado |
| Security list | `lab-private-sl` | todo tráfego interno da VCN (`10.0.0.0/16`) |
| Sub-rede pública | `lab-public-subnet` | `10.0.1.0/24` |
| Sub-rede privada | `lab-private-subnet` | `10.0.2.0/24`, sem IP público |

State próprio no bucket: `network-stack/terraform.tfstate`.

## Executar (pela pipeline)

Pré-requisito: o bucket da `remote-backend-stack`.

**Run workflow** → `target_stack = iac/network-stack` → `plan` (confira) → `apply`.

Destroy: só **depois** de destruir a `main-stack` (as VMs usam as sub-redes). Marque **destroy** e digite `iac/network-stack` em *confirm_destroy_path*.

## Variáveis

| Variável | Padrão | Observação |
| :--- | :--- | :--- |
| `bastion_allowed_cidr` | `0.0.0.0/0` | na pipeline: variable `BASTION_ALLOWED_CIDR` com o seu IP/32 |
| `project` / `environment` / `owner` / `cost_center` | `k8s-lab` / `lab` / `unassigned` / `always-free` | tags; na pipeline: variables `TAG_*` |
| `extra_tags` / `defined_tags` | `{}` | variables `TAG_EXTRA` / `TAG_DEFINED` (JSON) |

## Outputs (contrato com a main-stack)

A `main-stack` lê estes outputs com `terraform_remote_state`. Renomear ou remover um deles quebra a main-stack.

| Output | Uso |
| :--- | :--- |
| `vcn_id`, `vcn_cidr` | VCN |
| `public_subnet_id`, `public_subnet_cidr` | sub-rede pública (Bastion) |
| `private_subnet_id`, `private_subnet_cidr` | sub-rede privada (nós K8s e demais VMs internas) |
