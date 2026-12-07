# Evidências de Execução

Saídas reais obtidas em **PostgreSQL 16** (via `docker compose up`, fuso `America/Sao_Paulo`),
com a carga de 12.000 reservas do script `04_seed_data.sql`. Os tempos mudam a cada execução,
e as quantidades variam porque a carga usa `random()`.

## 1. Índices: `EXPLAIN ANALYZE` antes e depois

Script: `database/07_indexes_explain.sql`

| Consulta | Sem índice | Com índice | Ganho |
|---|---|---|---|
| `WHERE usuario_id = 450` | Seq Scan – 3,57 ms | Bitmap Index Scan (`idx_reserva_usuario`) – 0,18 ms | ~19x |
| `WHERE sala_id = 10` | Seq Scan – 1,80 ms | Bitmap Index Scan (`idx_reserva_sala`) – 0,36 ms | ~5x |

**Análise:** sem índice o PostgreSQL lê as 12.000 linhas e descarta quase todas
(`Rows Removed by Filter`). Com o índice B-Tree ele vai direto às linhas procuradas. O ganho
é maior em `usuario_id` (≈10 linhas de 12.000, muito seletivo) do que em `sala_id`
(240 linhas). Quanto maior a tabela, maior a diferença.

<details><summary>Saída completa</summary>

```
ANALYZE reserva;
ANALYZE
EXPLAIN ANALYZE
SELECT * FROM reserva WHERE usuario_id = 450;
                                             QUERY PLAN                                              
-----------------------------------------------------------------------------------------------------
 Seq Scan on reserva  (cost=0.00..280.00 rows=11 width=50) (actual time=0.714..3.524 rows=9 loops=1)
   Filter: (usuario_id = 450)
   Rows Removed by Filter: 11991
 Planning Time: 0.294 ms
 Execution Time: 3.574 ms
(5 rows)

CREATE INDEX idx_reserva_usuario ON reserva(usuario_id);
CREATE INDEX
ANALYZE reserva;
ANALYZE
EXPLAIN ANALYZE
SELECT * FROM reserva WHERE usuario_id = 450;
                                                         QUERY PLAN                                                          
-----------------------------------------------------------------------------------------------------------------------------
 Bitmap Heap Scan on reserva  (cost=4.37..38.91 rows=11 width=50) (actual time=0.103..0.128 rows=9 loops=1)
   Recheck Cond: (usuario_id = 450)
   Heap Blocks: exact=9
   ->  Bitmap Index Scan on idx_reserva_usuario  (cost=0.00..4.37 rows=11 width=0) (actual time=0.091..0.092 rows=9 loops=1)
         Index Cond: (usuario_id = 450)
 Planning Time: 0.288 ms
 Execution Time: 0.184 ms
(7 rows)

EXPLAIN ANALYZE
SELECT * FROM reserva WHERE sala_id = 10;
                                               QUERY PLAN                                               
--------------------------------------------------------------------------------------------------------
 Seq Scan on reserva  (cost=0.00..280.00 rows=240 width=50) (actual time=0.011..1.770 rows=240 loops=1)
   Filter: (sala_id = 10)
   Rows Removed by Filter: 11760
 Planning Time: 0.038 ms
 Execution Time: 1.802 ms
(5 rows)

CREATE INDEX idx_reserva_sala ON reserva(sala_id);
CREATE INDEX
ANALYZE reserva;
ANALYZE
EXPLAIN ANALYZE
SELECT * FROM reserva WHERE sala_id = 10;
                                                         QUERY PLAN                                                          
-----------------------------------------------------------------------------------------------------------------------------
 Bitmap Heap Scan on reserva  (cost=6.14..141.43 rows=240 width=50) (actual time=0.126..0.330 rows=240 loops=1)
   Recheck Cond: (sala_id = 10)
   Heap Blocks: exact=130
   ->  Bitmap Index Scan on idx_reserva_sala  (cost=0.00..6.08 rows=240 width=0) (actual time=0.102..0.102 rows=240 loops=1)
         Index Cond: (sala_id = 10)
 Planning Time: 0.231 ms
 Execution Time: 0.363 ms
(7 rows)
```
</details>

## 2. Concorrência: duas sessões simultâneas

Roteiro: `docs/roteiro_concorrencia.sql`. Cenário: **Naruto** (usuário 1) e **Sasuke**
(usuário 2) querem a **Sala Maracanã** no mesmo horário. As duas sessões estão conectadas como
`app_reservas`, e a sessão B começou 1,5 s depois da A.

**Resultado:**
1. A sessão A (Naruto) criou a reserva das 14:00 às 15:00 e ficou 4 s **sem dar COMMIT**.
2. A sessão B (Sasuke) chamou `pr_criar_reserva` para 14:30–15:30 e **ficou bloqueada**, esperando a A.
3. Assim que a A deu `COMMIT`, a B foi liberada e recebeu o erro. A constraint `EXCLUDE`
   detectou o conflito, e a procedure o converteu numa mensagem clara. O `CALL` da B levou
   **2,35 s**, que foi o tempo de espera.
4. No final, só existe **uma** reserva nesse horário: a do Naruto.

### Sessão A (Naruto)
```
Timing is on.
SELECT 'Sessao A (Naruto) inicio: ' || clock_timestamp()::time(0) AS log;
                log                 
------------------------------------
 Sessao A (Naruto) inicio: 23:38:55
(1 row)

Time: 1.823 ms
BEGIN;
BEGIN
Time: 0.328 ms
CALL pr_criar_reserva(1, 1, '2030-03-10 14:00:00', '2030-03-10 15:00:00', 30);
CALL
Time: 8.203 ms
SELECT 'Sessao A reservou (sem COMMIT), aguardando 4s: ' || clock_timestamp()::time(0) AS log;
                           log                           
---------------------------------------------------------
 Sessao A reservou (sem COMMIT), aguardando 4s: 23:38:55
(1 row)

Time: 0.349 ms
SELECT pg_sleep(4);
 pg_sleep 
----------
 
(1 row)

Time: 4044.598 ms (00:04.045)
COMMIT;
COMMIT
Time: 9.852 ms
SELECT 'Sessao A COMMIT: ' || clock_timestamp()::time(0) AS log;
            log            
---------------------------
 Sessao A COMMIT: 23:38:59
(1 row)

Time: 0.496 ms
```

### Sessão B (Sasuke)
```
Timing is on.
SELECT 'Sessao B (Sasuke) tentando reservar: ' || clock_timestamp()::time(0) AS log;
                      log                      
-----------------------------------------------
 Sessao B (Sasuke) tentando reservar: 23:38:57
(1 row)

Time: 1.401 ms
BEGIN;
BEGIN
Time: 0.309 ms
CALL pr_criar_reserva(1, 2, '2030-03-10 14:30:00', '2030-03-10 15:30:00', 20);
ERROR:  Conflito de horário: já existe uma reserva em "Sala Maracanã" de 10/03/2030 14:00 até 15:00.
CONTEXT:  PL/pgSQL function pr_criar_reserva(integer,integer,timestamp with time zone,timestamp with time zone,integer) line 54 at RAISE
Time: 2350.180 ms (00:02.350)
ROLLBACK;
ROLLBACK
Time: 0.370 ms
SELECT 'Sessao B terminou: ' || clock_timestamp()::time(0) AS log;
             log             
-----------------------------
 Sessao B terminou: 23:38:59
(1 row)

Time: 0.791 ms
```

### Conferência
```
reserva_id |   sala_nome   |  usuario_nome  |      hora_inicio       |        hora_fim        
------------+---------------+----------------+------------------------+------------------------
      12001 | Sala Maracanã | Naruto Uzumaki | 2030-03-10 14:00:00-03 | 2030-03-10 15:00:00-03
(1 row)
```

**Conclusão:** não há nenhum momento em que os dois usuários consigam reservar o mesmo
horário. O índice GiST da constraint `EXCLUDE` faz a segunda transação aguardar a primeira
e só então decide. A aplicação não faz nenhuma validação: tudo é garantido pelo banco.

## 3. Consultas analíticas

Script: `database/05_analytics.sql` (primeiras linhas de cada resultado).

**1. JOIN + Window Function: Ranking dos usuários que mais reservaram salas** — (10 rows)

```
    nome     | total_reservas | ranking 
-------------+----------------+---------
 Usuario 223 |             24 |       1
 Usuario 387 |             24 |       1
 Usuario 734 |             24 |       1
 Usuario 831 |             24 |       1
 Usuario 558 |             22 |       2
 Usuario 742 |             22 |       2
 ...
```

**2. CTE + Subconsulta: Salas com horas reservadas acima da média** — (22 rows)

```
            nome             | total_horas 
-----------------------------+-------------
 Sala Ninho do Urubu         |      409.50
 Sala Konoha                 |      401.75
 Sala Kame House             |      424.00
 Laboratório Câmara do Tempo |      412.25
 Sala 11                     |      402.75
 Sala 14                     |      424.50
 ...
```

**3. JOIN + GROUP BY/HAVING: Usuários com mais de 5 reservas no Bloco A** — (73 rows)

```
      nome      | qtd 
----------------+-----
 Usuario 652    |   8
 Usuario 42     |   6
 Usuario 13     |   6
 Usuario 344    |   7
 Usuario 453    |   7
 Usuario 563    |   6
 ...
```

**4. GROUP BY + ROLLUP: Totalizador por tipo de usuário e status** — (10 rows)

```
   tipo    |  status   | total 
-----------+-----------+-------
           |           | 12000
 PROFESSOR | CANCELADA |   184
 PROFESSOR | ATIVA     |  3665
 ADMIN     | CANCELADA |   220
 ALUNO     | ATIVA     |  4023
 ALUNO     | CANCELADA |   195
 ...
```

**5. LEFT JOIN: Data da reserva mais recente de cada usuário** — (1000 rows)

```
      nome      |     ultima_reserva     
----------------+------------------------
 Naruto Uzumaki | 2026-04-05 20:00:00-03
 Sasuke Uchiha  | 2025-11-23 01:00:00-03
 Sakura Haruno  | 2026-04-25 05:00:00-03
 Kakashi Hatake | 2026-03-19 13:00:00-03
 Iruka Umino    | 2026-05-12 15:00:00-03
 Tsunade Senju  | 2026-05-06 03:00:00-03
 ...
```
