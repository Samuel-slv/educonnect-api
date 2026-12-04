# 🎓 EduConnect API — Sistema de Gestão de Eventos Acadêmicos

Solução desenvolvida para a **Avaliação Final Prática de Banco de Dados**. Trata-se de uma API RESTful de alta performance projetada para gerenciar eventos, participantes e inscrições, com foco em **integridade transacional, prevenção de overbooking via lock pessimista e testes de concorrência extrema**.

---

## 🛠️ Tecnologias Utilizadas

* **API & Backend:** FastAPI (Python 3.11) + Uvicorn
* **Banco de Dados:** MySQL 8.0 (Engine InnoDB com controle transacional ACID)
* **Driver & ORM:** PyMySQL / SQLAlchemy
* **Validação de Dados:** Pydantic v2 (Validação estrita de schemas, e-mails e CPFs reais)
* **Containerização:** Docker & Docker Compose
* **Suíte de Testes:** PowerShell 5.1/7+ (`HttpWebRequest` multi-threaded)

---

## ⚡ Concorrência, Integridade & Regras de Negócio

* **Bloqueio Pessimista (`SELECT ... FOR UPDATE`):** Proteção nativa no nível de linha do InnoDB que impede *overbooking* em cenários de requisições simultâneas acima da capacidade do evento.
* **Integridade Referencial Nativa (`RESTRICT`):** Garante restrições de chave estrangeira, impedindo a exclusão acidental de entidades com vínculos ativos.
* **Validação do Ciclo de Vida:** Processamento de inscrições permitido estritamente para eventos no estado `ABERTO`.
* **Validação Sintática Integrada:** Rejeição automática de payloads malformados ou e-mails/CPFs inválidos (HTTP 422).

---

## 🚀 Como Executar a Aplicação

### 1. Pré-requisitos
* **Docker Desktop** instalado e em execução.
* **PowerShell** (no Windows) ou **Terminal/Bash** (no Linux/macOS).

### 2. Subir os Containers
Na raiz do projeto, execute no terminal:

```bash
docker compose up -d --build