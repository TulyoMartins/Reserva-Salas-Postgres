# Sistema de Reserva de Salas e Laboratórios (PostgreSQL)

Aplicação CLI em Python desenvolvida para a disciplina de Banco de Dados I. Toda a integridade declarativa e as regras de negócio estão encapsuladas diretamente no PostgreSQL através de PL/pgSQL, Triggers e Constraints avançadas.

##  Tecnologias

- **PostgreSQL 15+**

- **PL/pgSQL**

- **Python 3.10+** (psycopg 3 sem ORM)

##  Destaques do Projeto

- **Normalização**: Modelo em Terceira Forma Normal (3FN). DER conceitual, lógico e justificativa em [`docs/modelagem.md`](docs/modelagem.md).

- **Sem Conflito de Horário**: Utilização de `EXCLUDE USING gist (sala_id WITH =, periodo WITH &&)` para evitar reservas sobrepostas via motor do banco.

- **Triggers**: Auditoria automática e restrição do limite de reservas por usuário.

- **Functions/Procedures**: `pr_criar_reserva`, `pr_cancelar_reserva`, `taxa_ocupacao(sala, mes)` e `pr_atualizar_ocupacao` (refresh da materialized view), com mensagens via `RAISE EXCEPTION`.

- **Concorrência**: roteiro com duas sessões simultâneas em `database/08_concorrencia.sql`.

- **Segurança RBAC**: Permissões gerenciadas via Role `app_reservas` sem acesso direto às tabelas base.

##  Como Executar

1. **Rodar Scripts no PostgreSQL** (na ordem):

   ```bash

   psql -U postgres -f database/01_schema.sql

   psql -U postgres -f database/02_functions_triggers.sql

   psql -U postgres -f database/03_views.sql

   psql -U postgres -f database/04_seed_data.sql

   psql -U postgres -f database/05_analytics.sql

   psql -U postgres -f database/06_security.sql

   psql -U postgres -f database/07_indexes_explain.sql

   # 08_concorrencia.sql e um roteiro para executar em DOIS terminais (nao rode com -f)

   ```

2. **Instalar dependências e executar a aplicação**:

   ```bash
   pip install -r app/requirements.txt
   python app/main.py
   ```

> Se a porta ou o banco do seu PostgreSQL forem diferentes, ajuste `DB_URI` em `app/main.py`.
