# Kubernetes na Oracle Cloud Always Free, com Terraform e GitHub Actions

![Terraform](https://img.shields.io/badge/Terraform-1.17-844FBA?logo=terraform&logoColor=white)
![OCI Provider](https://img.shields.io/badge/oracle%2Foci-~%3E%209.11-F80000)
![Kubernetes](https://img.shields.io/badge/Kubernetes-kind%20%7C%20kubeadm-326CE5?logo=kubernetes&logoColor=white)
![Oracle Cloud](https://img.shields.io/badge/Oracle%20Cloud-Always%20Free-F80000?logo=oracle&logoColor=white)
![Licença](https://img.shields.io/badge/Licen%C3%A7a-MIT-green.svg)

Faça **fork**, cadastre **7 secrets** e rode a pipeline: em cerca de 15 minutos você tem um **cluster Kubernetes com 1 master e 2 workers** numa rede privada da Oracle Cloud, com Bastion, state remoto com trava e VMs que ligam e desligam sozinhas. **Custo zero** dentro do Always Free.

👉 **Comece aqui: [docs/00-do-zero.md](docs/00-do-zero.md)** (passo a passo para quem nunca usou OCI).

---

## O que é criado

```mermaid
flowchart LR
    GH[GitHub Actions] -->|1. apply| RB[(Bucket do state<br/>remote-backend-stack)]
    GH -->|2. apply| NS[network-stack]
    GH -->|3. plan / apply| MS[main-stack]
    GH -.->|opcional| BS[budget-stack<br/>budget R$ 20]
    NS -. state + lock .-> RB
    MS -. state + lock .-> RB
    BS -. state + lock .-> RB
    NS --> VCN[VCN lab-vcn-iad 10.10.0.0/16]
    MS -->|VMs| VCN
    VCN --> PUB[Sub-rede pública<br/>srv-bst-iad-01 Bastion]
    VCN --> PRIV[Sub-rede privada<br/>srv-k8s-iad-01: kind<br/>1 master + 2 workers]
    PRIV -->|saída| NAT[NAT Gateway]
    YOU[Você] -->|SSH| PUB
    PUB -->|ProxyJump| PRIV
```

| VM | Função | Shape | Recursos | IP |
| :--- | :--- | :--- | :--- | :--- |
| `srv-bst-iad-01` | Bastion (única porta aberta: SSH) | `VM.Standard.E2.1.Micro` | 1/8 OCPU, 1 GB | público + `10.10.1.5` |
| `srv-k8s-iad-01` | Cluster kind: `lab-control-plane` + `lab-worker` + `lab-worker2` (containers) | `VM.Standard.A1.Flex` (ARM) | 2 OCPUs, 12 GB | `10.10.2.11` |

Os nomes levam o código da região e cada conta tem a sua faixa de IP: Ashburn (`iad`) usa `10.10.0.0/16` e Madrid (`mad`), `srv-bst-mad-01` / `srv-k8s-mad-01` em `10.20.0.0/16` (Bastion `10.20.1.5`, API `10.20.2.11`). O IP público do Bastion é definido pela OCI. Tabela completa: [docs/00-do-zero.md](docs/00-do-zero.md#o-que-será-criado-e-quanto-custa).

- **Kubernetes instalado automaticamente** por cloud-init: Docker + [kind](https://kind.sigs.k8s.io/) com master e workers numa VM só (ou, com `cluster_mode = "kubeadm"`, um nó por VM).
- **Autoscaling para estudar**: KEDA (pods) e Karpenter simulado com KWOK (nós): [docs/01-keda-karpenter.md](docs/01-keda-karpenter.md).
- **API em `10.10.2.11:6443`**, alcançada pelo Bastion (`ssh -L 6443:10.10.2.11:6443`). Os deploys do repo [aleknots/kubernetes](https://github.com/aleknots/kubernetes) (docker-mailserver, backstage, sre-portfolio) usam esse túnel; as imagens precisam ser `linux/arm64`.
- **Trava de custo**: o plan falha se a configuração passar do Always Free (2 OCPUs / 12 GB ARM, 200 GB de disco).
- **Budget de R$ 20** (opcional, `budget-stack`): alerta por e-mail se a conta começar a gerar custo.
- **Resource Scheduler**: liga 08:30 e desliga 18:30 (`America/Sao_Paulo`).
- **AD escolhido sozinho**: a cada minuto a pipeline consulta a capacidade ARM e tenta criar o nó (no AD livre, ou girando entre os ADs, já que o relatório de capacidade costuma errar para menos); se a espera acabar, ela se relança sozinha até conseguir. Para pedir uma VM menor enquanto falta capacidade, use as variables `MASTER_OCPUS` e `MASTER_MEMORY` (ex.: 1 OCPU / 6 GB).
- **State no Object Storage** com versionamento e lock (backend nativo `oci` do Terraform).

---

## Estrutura

```text
.
├── docs/00-do-zero.md               # guia completo: conta, IAM, secrets, pipeline, acesso ao cluster
├── .github/workflows/
│   ├── provisioning-iac-oci.yml     # pipeline Terraform (plan / apply / destroy)
│   └── yaml-lint.yml
└── iac/
    ├── remote-backend-stack/        # Stack 1: bucket do state
    ├── network-stack/               # Stack 2: VCN, gateways, rotas, security lists, sub-redes
    ├── main-stack/                  # Stack 3: VMs, Kubernetes, agendamentos (usa a rede da stack 2)
    │   └── templates/k8s-node.sh.tftpl   # bootstrap do Kubernetes (cloud-init)
    ├── budget-stack/                # Stack 4 (opcional): budget de R$ 20 com alertas por e-mail
    └── scripts/
        ├── check-arm-capacity.py    # pipeline: consulta a capacidade ARM de cada AD antes do apply
        └── destroy-all.sh           # limpeza de emergência (só recursos deste projeto)
```

## Secrets do GitHub Actions

| Secret | Obrigatório |
| :--- | :-: |
| `OCI_TENANCY_OCID`, `OCI_USER_OCID`, `OCI_FINGERPRINT`, `OCI_REGION` | sim |
| `OCI_PRIVATE_KEY` (conteúdo do `.pem` da API key) | sim |
| `SSH_PUBLIC_KEY` (chave pública OpenSSH, uma linha) | sim |
| `OCI_COMPARTMENT_OCID` (padrão: compartimento raiz) | não |
| `BUDGET_ALERT_EMAIL` (e-mail dos alertas da `budget-stack`) | só para o budget |

Os secrets ficam **dentro de um GitHub Environment por conta OCI** (ex.: `ashburn` e `madrid`), não em Repository secrets: o mesmo repositório cuida de várias contas, cada uma com o seu state e a sua fila. O campo **account** do Run workflow escolhe a conta, e a variable de repositório `OCI_ACCOUNTS` (ex.: `["ashburn","madrid"]`) diz em quais contas rodam push, PR e o agendamento.

Como obter cada um e a política IAM necessária: [docs/00-do-zero.md](docs/00-do-zero.md#passo-3-iam--grupo-usuário-e-política).

### Passo a passo: environments `ashburn` e `madrid`

Cada conta OCI tem a sua tenancy, o seu usuário `svc_terraform` e a sua API key: faça os passos 3 e 4 do [guia](docs/00-do-zero.md) **em cada conta** antes de cadastrar os secrets dela.

1. **Settings** → **Environments** → **New environment** → nome `ashburn` → **Configure environment**.
2. Na tela *Configure ashburn*:
   - **Required reviewers** e **Wait timer**: deixe **desmarcados**. Com eles, toda execução (inclusive o agendamento e o relançamento automático do apply) fica parada esperando aprovação.
   - **Deployment branches and tags**: deixe `No restriction`.
   - **Environment secrets** → **Add environment secret**, um por linha da tabela abaixo, com os dados da conta de Ashburn.
3. Repita os passos 1 e 2 com o nome `madrid` e os dados da conta de Madrid.
4. **Settings** → **Secrets and variables** → **Actions** → aba **Variables** → **New repository variable**: `OCI_ACCOUNTS` = `["ashburn","madrid"]`.
5. Na aba **Secrets** da mesma tela, apague os **Repository secrets** que sobraram de antes dos environments. Um secret do repositório vale para todo environment que não tiver um com o mesmo nome, e uma conta acabaria usando o valor da outra.
6. **Actions** → **Terraform OCI (Plan, Apply, Destroy)** → **Run workflow**: escolha a conta em **account** e rode a [ordem da pipeline](#pipeline) para cada uma.

| Secret | `ashburn` | `madrid` |
| :--- | :--- | :--- |
| `OCI_TENANCY_OCID` | OCID da tenancy de Ashburn | OCID da tenancy de Madrid |
| `OCI_USER_OCID` | OCID do `svc_terraform` de Ashburn | OCID do `svc_terraform` de Madrid |
| `OCI_FINGERPRINT` | fingerprint da API key de Ashburn | fingerprint da API key de Madrid |
| `OCI_PRIVATE_KEY` | `.pem` inteiro da API key de Ashburn | `.pem` inteiro da API key de Madrid |
| `OCI_REGION` | `us-ashburn-1` | `eu-madrid-3` |
| `OCI_COMPARTMENT_OCID` | OCID da tenancy (ou de um compartimento) de Ashburn | OCID da tenancy (ou de um compartimento) de Madrid |
| `SSH_PUBLIC_KEY` | sua chave pública SSH | a mesma chave (ou outra, se preferir) |
| `BUDGET_ALERT_EMAIL` | e-mail dos alertas (opcional) | e-mail dos alertas (opcional) |

Variables por conta (ex.: `MASTER_OCPUS`, `K8S_AD`, `BASTION_ALLOWED_CIDR`) também podem ir em **Environment variables**, valendo só para aquela conta; criadas na aba **Variables** do repositório, valem para as duas.

**Madrid 3 não tem o shape gratuito do Bastion (`VM.Standard.E2.1.Micro`).** Lá o lab usa **uma VM só**: o `srv-k8s-mad-01` fica na sub-rede pública, com IP público (`10.20.1.11` na VCN), o A1 inteiro (2 OCPUs / 12 GB) e faz também o papel de Bastion. No environment `madrid`, crie esta **Environment variable** (e apague `BASTION_SHAPE`, `MASTER_OCPUS` e `MASTER_MEMORY` de lá, se existirem):

| Environment variable (`madrid`) | Valor |
| :--- | :--- |
| `SINGLE_PUBLIC_NODE` | `true` |

O SSH continua liberado só para `BASTION_ALLOWED_CIDR` (recomendado: o seu IP `/32`), e a API do Kubernetes (6443) não fica exposta: use o túnel SSH do output `kubectl_tunnel_command`.

## Pipeline

**Actions → Terraform OCI (Plan, Apply, Destroy) → Run workflow**, escolha a conta (`account`) e rode, um de cada vez por conta:

1. `iac/remote-backend-stack` + `apply` (bucket do state)
2. `iac/network-stack` + `plan`, depois `apply` (rede)
3. `iac/main-stack` + `plan`, depois `apply` (VMs e Kubernetes)
4. Opcional: `iac/budget-stack` + `plan`, depois `apply` (budget de R$ 20 com alertas por e-mail; [passo 6.1](docs/00-do-zero.md#61-budget-de-custo-r-20))

Antes de criar o nó ARM, a pipeline consulta em qual AD há máquina livre e usa esse AD (tabela **Capacidade ARM** no Summary da execução). Essa consulta precisa da linha `manage compute-capacity-reports` na política IAM ([passo 3.3](docs/00-do-zero.md#33-política-terraformiacpolicy)). Se não houver vaga, o `apply` passa até ~5h30 tentando criar a cada minuto, girando entre os ADs, e, se acabar sem vaga, dispara sozinho um novo `apply` que continua tentando; um agendamento a cada 30 minutos também tenta enquanto o Bastion existir e o nó não ([passo 6](docs/00-do-zero.md#passo-6-rodar-a-pipeline)).

Push/PR em `iac/**` roda apenas `plan` da network-stack e da main-stack. Destroy na ordem inversa: `iac/main-stack`, depois `iac/network-stack` (marque *destroy* e confirme digitando o caminho da stack). A `budget-stack` é independente e pode ser destruída a qualquer momento.

**Tudo roda pelo GitHub Actions**: não é preciso Terraform nem OCI CLI no seu computador.

## Documentação das stacks

- [iac/README.md](iac/README.md): por que stacks separadas, ordem de execução e limpeza
- [iac/remote-backend-stack/README.md](iac/remote-backend-stack/README.md)
- [iac/network-stack/README.md](iac/network-stack/README.md): rede e outputs consumidos pela main-stack
- [iac/main-stack/README.md](iac/main-stack/README.md): variáveis, outputs e personalização
- [iac/budget-stack/README.md](iac/budget-stack/README.md): budget de custo e alertas por e-mail

## Validação (01/12/2026)

- Toda execução da pipeline (inclusive o `plan` automático de cada push em `iac/**`) roda `terraform fmt -check` e `terraform validate` antes do plan/apply (Terraform 1.17, provider `oracle/oci` ~> 9.11).
- O template de cloud-init (`k8s-node.sh.tftpl`) passa no `bash -n` e o `destroy-all.sh` no `shellcheck`.
- O `apply` precisa de uma conta OCI e dos secrets acima, por isso roda só pela pipeline: o plan já falha se a configuração sair do Always Free.

## Licença

[MIT](LICENSE)
