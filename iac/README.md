# 🌩️ OCI - Stacks do Terraform

```text
iac/
├── remote-backend-stack/  # Stack 1: bucket de Object Storage do state remoto (rodar primeiro)
├── main-stack/            # Stack 2: VCN + Bastion + 2 nós K8s ARM + Kubernetes (state no bucket da stack 1)
└── scripts/destroy-all.sh # limpeza de emergência, só com os nomes deste projeto
```

## Por que duas stacks?

A main-stack guarda o state no bucket. Esse bucket precisa existir **antes**, e não pode guardar o próprio state (problema do ovo e da galinha). Por isso:

1. **`remote-backend-stack`** cria o bucket `iac-tfstate-bucket` (versionado, privado, protegido contra destroy). O state dela é local; na pipeline, se o bucket já existir, ele é importado a cada execução.
2. **`main-stack`** usa o backend nativo `oci` do Terraform (1.12+), com state no bucket e **lock**.

## Ordem de execução

Pela pipeline (recomendado), veja o [guia do zero](../docs/00-do-zero.md#passo-6-rodar-a-pipeline). Localmente (Terraform ≥ 1.12):

```bash
# 1. bucket do state
cd iac/remote-backend-stack
cp terraform.tfvars.example terraform.tfvars && nano terraform.tfvars
terraform init && terraform apply
terraform output backend_hcl_example        # copie para o backend.hcl da main-stack

# 2. infraestrutura
cd ../main-stack
cp terraform.tfvars.example terraform.tfvars && nano terraform.tfvars
cp backend.hcl.example backend.hcl && nano backend.hcl
terraform init -backend-config=backend.hcl
terraform plan
terraform apply
```

Onde achar `tenancy_ocid`, `user_ocid`, `fingerprint`, `region`, `compartment_ocid` e o `namespace` do `backend.hcl`: [guia do zero, passo 4.1](../docs/00-do-zero.md#41-onde-achar-cada-parâmetro).

### Criar só a rede primeiro (opcional)

Para validar credenciais e rede antes das VMs, aplique apenas os recursos do `network.tf`:

```bash
cd iac/main-stack
terraform apply \
  -target=oci_core_vcn.k8s_vcn \
  -target=oci_core_internet_gateway.k8s_ig \
  -target=oci_core_nat_gateway.k8s_nat_gw \
  -target=oci_core_route_table.k8s_public_rt \
  -target=oci_core_route_table.k8s_private_rt \
  -target=oci_core_security_list.bastion_sl \
  -target=oci_core_security_list.k8s_private_sl \
  -target=oci_core_subnet.bastion_subnet \
  -target=oci_core_subnet.k8s_private_subnet
```

Depois, um `terraform apply` sem `-target` cria o resto (Bastion, nós e agendamentos).

Permissões IAM (grupo `TerraformGroup` no Identity Domain **Default**) e secrets: veja o [guia do zero](../docs/00-do-zero.md#passo-3-iam--grupo-usuário-e-política).

## Limpeza

```bash
bash iac/scripts/destroy-all.sh                         # destroy da main-stack + órfãos do projeto
bash iac/scripts/destroy-all.sh --include-state-bucket  # também apaga o bucket do state
```

O script só toca em `srv-bst-01`, `srv-k8s-NN`, `k8s-vcn`, agendamentos `sched-*-vms-*`, a política `resource-scheduler-k8s-policy` e, se pedido, o bucket do state. Outros recursos do compartimento não são afetados.
