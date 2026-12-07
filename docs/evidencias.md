# Evidências de Execução

Saídas reais obtidas em **PostgreSQL 16** (via `docker compose up`, fuso `America/Sao_Paulo`),
com a carga de 12.000 reservas do script `04_seed_data.sql`. Os tempos mudam a cada execução,
e as quantidades variam porque a carga usa `random()`.

## 1. Índices: `EXPLAIN ANALYZE` antes e depois

Script: `database/07_indexes_explain.sql`

| Consulta | Sem índice | Com índice | Ganho |
|---|---|---|---|
| `WHERE usuario_id = 450` | Seq Scan – 1,97 ms | Bitmap Index Scan (`idx_reserva_usuario`) – 0,08 ms | ~23x |
| `WHERE sala_id = 10` | Seq Scan – 0,70 ms | Bitmap Index Scan (`idx_reserva_sala`) – 0,17 ms | ~4x |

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
 Seq Scan on reserva  (cost=0.00..280.00 rows=11 width=50) (actual time=0.216..1.947 rows=8 loops=1)
   Filter: (usuario_id = 450)
   Rows Removed by Filter: 11992
 Planning Time: 0.156 ms
 Execution Time: 1.966 ms
(5 rows)

CREATE INDEX idx_reserva_usuario ON reserva(usuario_id);
CREATE INDEX
ANALYZE reserva;
ANALYZE
EXPLAIN ANALYZE
SELECT * FROM reserva WHERE usuario_id = 450;
                                                         QUERY PLAN                                                          
-----------------------------------------------------------------------------------------------------------------------------
 Bitmap Heap Scan on reserva  (cost=4.37..38.91 rows=11 width=50) (actual time=0.045..0.053 rows=8 loops=1)
   Recheck Cond: (usuario_id = 450)
   Heap Blocks: exact=8
   ->  Bitmap Index Scan on idx_reserva_usuario  (cost=0.00..4.37 rows=11 width=0) (actual time=0.039..0.040 rows=8 loops=1)
         Index Cond: (usuario_id = 450)
 Planning Time: 0.182 ms
 Execution Time: 0.084 ms
(7 rows)

EXPLAIN ANALYZE
SELECT * FROM reserva WHERE sala_id = 10;
                                               QUERY PLAN                                               
--------------------------------------------------------------------------------------------------------
 Seq Scan on reserva  (cost=0.00..280.00 rows=240 width=50) (actual time=0.044..0.685 rows=240 loops=1)
   Filter: (sala_id = 10)
   Rows Removed by Filter: 11760
 Planning Time: 0.057 ms
 Execution Time: 0.704 ms
(5 rows)

CREATE INDEX idx_reserva_sala ON reserva(sala_id);
CREATE INDEX
ANALYZE reserva;
ANALYZE
EXPLAIN ANALYZE
SELECT * FROM reserva WHERE sala_id = 10;
                                                         QUERY PLAN                                                          
-----------------------------------------------------------------------------------------------------------------------------
 Bitmap Heap Scan on reserva  (cost=6.14..141.43 rows=240 width=50) (actual time=0.065..0.150 rows=240 loops=1)
   Recheck Cond: (sala_id = 10)
   Heap Blocks: exact=129
   ->  Bitmap Index Scan on idx_reserva_sala  (cost=0.00..6.08 rows=240 width=0) (actual time=0.049..0.049 rows=240 loops=1)
         Index Cond: (sala_id = 10)
 Planning Time: 0.138 ms
 Execution Time: 0.169 ms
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
   **2,36 s**, que foi o tempo de espera.
4. No final, só existe **uma** reserva nesse horário: a do Naruto.

### Sessão A (Naruto)
```
Timing is on.
SELECT 'Sessao A (Naruto) inicio: ' || clock_timestamp()::time(0) AS log;
                log                 
------------------------------------
 Sessao A (Naruto) inicio: 21:48:21
(1 row)

Time: 0.881 ms
BEGIN;
BEGIN
Time: 0.120 ms
CALL pr_criar_reserva(1, 1, '2030-03-10 14:00:00', '2030-03-10 15:00:00', 30);
CALL
Time: 4.941 ms
SELECT 'Sessao A reservou (sem COMMIT), aguardando 4s: ' || clock_timestamp()::time(0) AS log;
                           log                           
---------------------------------------------------------
 Sessao A reservou (sem COMMIT), aguardando 4s: 21:48:21
(1 row)

Time: 0.173 ms
SELECT pg_sleep(4);
 pg_sleep 
----------
 
(1 row)

Time: 4001.776 ms (00:04.002)
COMMIT;
COMMIT
Time: 1.204 ms
SELECT 'Sessao A COMMIT: ' || clock_timestamp()::time(0) AS log;
            log            
---------------------------
 Sessao A COMMIT: 21:48:25
(1 row)

Time: 0.265 ms
```

### Sessão B (Sasuke)
```
Timing is on.
SELECT 'Sessao B (Sasuke) tentando reservar: ' || clock_timestamp()::time(0) AS log;
                      log                      
-----------------------------------------------
 Sessao B (Sasuke) tentando reservar: 21:48:23
(1 row)

Time: 0.654 ms
BEGIN;
BEGIN
Time: 0.098 ms
CALL pr_criar_reserva(1, 2, '2030-03-10 14:30:00', '2030-03-10 15:30:00', 20);
Time: 2360.843 ms (00:02.361)
ROLLBACK;
ERROR:  Conflito de horário: a sala "Sala Maracanã" já está reservada de 10/03/2030 14:00 até 15:00 nesse período.
CONTEXT:  PL/pgSQL function pr_criar_reserva(integer,integer,timestamp with time zone,timestamp with time zone,integer) line 54 at RAISE
ROLLBACK
Time: 0.179 ms
SELECT 'Sessao B terminou: ' || clock_timestamp()::time(0) AS log;
             log             
-----------------------------
 Sessao B terminou: 21:48:25
(1 row)

Time: 0.191 ms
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

**1. Window Function: Ranking dos usuários que mais reservaram salas** — (10 rows)

```
    nome     | total_reservas | ranking 
-------------+----------------+---------
 Usuario 565 |             24 |       1
 Usuario 347 |             23 |       2
 Usuario 355 |             23 |       2
 Usuario 549 |             22 |       3
 Usuario 742 |             22 |       3
 Usuario 938 |             22 |       3
 ...
```

**2. CTE: Salas com ocupação acima da média geral** — (26 rows)

```
        nome        | total_horas 
--------------------+-------------
 Sala Maracanã      |      413.50
 Sala Gávea         |      404.25
 Laboratório Hokage |      400.75
 Sala Akatsuki      |      413.25
 Sala 12            |      401.00
 Sala 13            |      415.00
 ...
```

**3. Subconsulta no HAVING: Usuários que reservaram no Bloco A** — (44 rows)

```
    nome     | qtd 
-------------+-----
 Usuario 652 |   6
 Usuario 556 |   7
 Usuario 160 |   6
 Usuario 315 |   7
 Usuario 803 |   7
 Mestre Kame |   8
 ...
```

**4. GROUP BY + ROLLUP: Totalizador por tipo de usuário e status** — (10 rows)

```
   tipo    |  status   | total 
-----------+-----------+-------
           |           | 12000
 PROFESSOR | CANCELADA |   188
 PROFESSOR | ATIVA     |  3657
 ADMIN     | CANCELADA |   193
 ALUNO     | ATIVA     |  4001
 ALUNO     | CANCELADA |   191
 ...
```

**5. Subconsulta Correlacionada: Última reserva realizada por usuário** — (1000 rows)

```
      nome      |     ultima_reserva     
----------------+------------------------
 Naruto Uzumaki | 2026-04-30 12:00:00-03
 Sasuke Uchiha  | 2026-05-08 19:00:00-03
 Sakura Haruno  | 2026-01-27 15:00:00-03
 Kakashi Hatake | 2026-05-06 10:00:00-03
 Iruka Umino    | 2026-05-16 02:00:00-03
 Tsunade Senju  | 2025-12-08 15:00:00-03
 ...
```
