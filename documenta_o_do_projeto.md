# EduConnect — Sistema de Gestão de Eventos Acadêmicos

Sistema desenvolvido como avaliação prática de **Sistemas de Banco de Dados I**. A solução gerencia inscrições em cursos, palestras e workshops com foco em **integridade relacional, controle estrito de concorrência e prevenção de race condition** na disputa por vagas.

---

## 📌 1. Dúvida Frequente: Preciso sempre abrir o Docker Desktop?

**SIM.** O Docker Desktop é o "motor" que roda os containers (o banco de dados MySQL e a API Python/FastAPI) dentro do seu computador.

- **Para rodar ou testar o projeto:** O Docker Desktop **deve estar aberto** com a luz verde (**Engine running**) no canto inferior esquerdo.
- **Se o Docker Desktop estiver fechado:** A API não responderá no navegador e o DBeaver não conseguirá conectar ao MySQL (apresentando erros de *connection refused* ou *pipe error*).
- **Dica:** Se quiser que ele abra sozinho ao ligar o computador, você pode marcar a opção *`Start Docker Desktop when you sign in to your computer`* nas configurações do Docker Desktop.

---

## 🏗️ 2. Como cada parte da solução funciona

A arquitetura foi dividida em três camadas principais interligadas:

```
[ Cliente / Browser / Insomnia ]
              │
              ▼ (Porta 8000)
     [ API Backend: FastAPI ]
              │
              ▼ (Porta 3306 - Transação & Locking)
   [ SGBD: MySQL 8.0 (InnoDB) ]
```

### A. Banco de Dados — MySQL 8.0 (`init.sql`)
- **Tabelas Principais:**
  - `participante`: Armazena dados cadastrais (`nome`, `email`, `cpf`). Possui restrições `UNIQUE` no e-mail e CPF para impedir duplicidades direto no SGBD.
  - `evento`: Gerencia os eventos (`titulo`, `capacidade_maxima`, `situacao`). A situação segue um ciclo de vida estrito (`PLANEJADO`, `ABERTO`, `ENCERRADO`, `CANCELADO`).
  - `inscricao`: Tabela associativa (N:N) que registra a participação (`situacao`: `CONFIRMADA` ou `CANCELADA`).
- **Garantia de Integridade:** As regras de unicidade, obrigatoriedade (`NOT NULL`) e restrições de verificação (`CHECK`) foram codificadas na própria DDL do banco para garantir que registros inválidos não sejam salvos, independentemente de onde venha a requisição.

### B. Backend — FastAPI & Python (`app/`)
- **`app/database.py`:** Gerencia a conexão atômica com o MySQL via driver `pymysql` com `autocommit=False`.
- **`app/schemas.py`:** Modela e valida os dados recebidos via Pydantic (validando formato de e-mail e campos obrigatórios).
- **`app/main.py`:** Implementa as rotas RESTful e a regra de concorrência.
- **Mecanismo Anti-Race Condition (`SELECT ... FOR UPDATE`):**
  Na rota `POST /inscricoes`, a API abre uma transação e aplica um **bloqueio pessimista** na linha do evento desejado. Isso faz com que requisições concorrentes aguardem em fila. Se a capacidade máxima for atingida durante a validação, a API cancela a operação (`ROLLBACK`) e retorna erro HTTP `400 Bad Request`.

### C. Infraestrutura — Docker & Docker Compose (`docker-compose.yml`)
- Subida unificada dos containers `educonnect_mysql` e `educonnect_api`.
- **Isolamento de Segurança:** As portas estão mapeadas exclusivamente em `127.0.0.1:8000` e `127.0.0.1:3306`, bloqueando conexões externas vindas da rede local corporativa/hospitalar.

---

## 🚀 3. Como executar e utilizar a aplicação

### Passo 1: Iniciar os Serviços
1. Abra o **Docker Desktop** e aguarde o status **Engine running**.
2. No terminal da pasta do projeto, execute:
   ```bash
   docker-compose up -d
   ```
3. Verifique o status dos containers:
   ```bash
   docker ps
   ```

### Passo 2: Testar a API no Navegador (Swagger UI)
1. Acesse: `http://localhost:8000/docs`
2. Na rota `GET /eventos/disponiveis`, clique em **Try it out** e depois em **Execute** para ver os eventos iniciais populados.
3. Para realizar um cadastro ou inscrição, utilize o botão **Try it out**, edite o JSON com os dados de teste e clique em **Execute**.

### Passo 3: Visualizar o Banco no DBeaver
1. Abra o **DBeaver** e crie uma nova conexão **MySQL**.
2. Dados de conexão:
   - **Host:** `localhost`
   - **Porta:** `3306`
   - **Database:** `educonnect_db`
   - **Usuário:** `root`
   - **Senha:** `rootpassword`
3. Abra um **Novo Script SQL** (`Ctrl + ]`) para visualizar as tabelas e executar as consultas relatoriais.

### Passo 4: Executar Testes via Insomnia
1. Abra o **Insomnia**.
2. Vá em **Import** e selecione o arquivo `insomnia_collection.json` localizado na raiz do projeto.
3. Todas as requisições (cadastros, abertura de eventos, inscrições e consultas) estarão organizadas e prontas para envio em um clique.

---

## 📊 4. Consultas Relatoriais Exigidas (SQL para DBeaver)

Você pode rodar estas 5 consultas no DBeaver para demonstrar os relatórios solicitados no case:

```sql
-- 1. Quantidade de participantes confirmados por evento
SELECT e.id, e.titulo, COUNT(i.id) AS participantes_confirmados
FROM evento e
LEFT JOIN inscricao i ON e.id = i.evento_id AND i.situacao = 'CONFIRMADA'
GROUP BY e.id, e.titulo;

-- 2. Quantidade de vagas restantes por evento
SELECT e.id, e.titulo, e.capacidade_maxima,
       (e.capacidade_maxima - COUNT(CASE WHEN i.situacao = 'CONFIRMADA' THEN 1 END)) AS vagas_restantes
FROM evento e
LEFT JOIN inscricao i ON e.id = i.evento_id
GROUP BY e.id, e.titulo, e.capacidade_maxima;

-- 3. Eventos sem nenhuma inscrição
SELECT e.id, e.titulo, e.situacao
FROM evento e
LEFT JOIN inscricao i ON e.id = i.evento_id
WHERE i.id IS NULL;

-- 4. Participantes inscritos em mais de um evento
SELECT p.id, p.nome, COUNT(DISTINCT i.evento_id) AS total_eventos
FROM participante p
JOIN inscricao i ON p.id = i.participante_id
WHERE i.situacao = 'CONFIRMADA'
GROUP BY p.id, p.nome
HAVING COUNT(DISTINCT i.evento_id) > 1;

-- 5. Eventos que atingiram a capacidade máxima
SELECT e.id, e.titulo, e.capacidade_maxima, COUNT(i.id) AS total_confirmados
FROM evento e
JOIN inscricao i ON e.id = i.evento_id AND i.situacao = 'CONFIRMADA'
GROUP BY e.id, e.titulo, e.capacidade_maxima
HAVING COUNT(i.id) >= e.capacidade_maxima;
```

---

## 🛑 5. Como desligar o ambiente

Quando terminar de usar ou apresentar:
```bash
docker-compose down
```
Este comando encerra os containers com segurança sem apagar os dados armazenados no volume do MySQL.