# Evidências de Execução

Saídas reais obtidas em **PostgreSQL 16** (via `docker compose up`), com a carga de
12.000 reservas do script `04_seed_data.sql`. Os valores de tempo mudam a cada execução
e os nomes/quantidades variam porque a carga usa `random()`.

## 1. Índices: `EXPLAIN ANALYZE` antes e depois

Script: `database/07_indexes_explain.sql`

| Consulta | Sem índice | Com índice | Ganho |
|---|---|---|---|
| `WHERE usuario_id = 450` | Seq Scan – 0,91 ms | Bitmap Index Scan (`idx_reserva_usuario`) – 0,05 ms | ~18x |
| `WHERE sala_id = 10` | Seq Scan – 0,60 ms | Bitmap Index Scan (`idx_reserva_sala`) – 0,19 ms | ~3x |

**Análise:** sem índice o PostgreSQL lê as 12.000 linhas e descarta quase todas
(`Rows Removed by Filter`). Com o índice B-Tree ele vai direto às linhas procuradas. O ganho
é maior em `usuario_id` (≈20 linhas de 12.000, muito seletivo) do que em `sala_id`
(240 linhas). Quanto maior a tabela, maior a diferença.

<details><summary>Saída completa</summary>

```
ANALYZE reserva;
ANALYZE
EXPLAIN ANALYZE
SELECT * FROM reserva WHERE usuario_id = 450;
                                              QUERY PLAN                                              
------------------------------------------------------------------------------------------------------
 Seq Scan on reserva  (cost=0.00..280.00 rows=20 width=50) (actual time=0.115..0.895 rows=20 loops=1)
   Filter: (usuario_id = 450)
   Rows Removed by Filter: 11980
 Planning Time: 0.120 ms
 Execution Time: 0.910 ms
(5 rows)

CREATE INDEX idx_reserva_usuario ON reserva(usuario_id);
CREATE INDEX
ANALYZE reserva;
ANALYZE
EXPLAIN ANALYZE
SELECT * FROM reserva WHERE usuario_id = 450;
                                                          QUERY PLAN                                                          
------------------------------------------------------------------------------------------------------------------------------
 Bitmap Heap Scan on reserva  (cost=4.44..58.90 rows=20 width=50) (actual time=0.013..0.032 rows=20 loops=1)
   Recheck Cond: (usuario_id = 450)
   Heap Blocks: exact=18
   ->  Bitmap Index Scan on idx_reserva_usuario  (cost=0.00..4.44 rows=20 width=0) (actual time=0.009..0.009 rows=20 loops=1)
         Index Cond: (usuario_id = 450)
 Planning Time: 0.190 ms
 Execution Time: 0.051 ms
(7 rows)

EXPLAIN ANALYZE
SELECT * FROM reserva WHERE sala_id = 10;
                                               QUERY PLAN                                               
--------------------------------------------------------------------------------------------------------
 Seq Scan on reserva  (cost=0.00..280.00 rows=240 width=50) (actual time=0.010..0.536 rows=240 loops=1)
   Filter: (sala_id = 10)
   Rows Removed by Filter: 11760
 Planning Time: 0.092 ms
 Execution Time: 0.604 ms
(5 rows)

CREATE INDEX idx_reserva_sala ON reserva(sala_id);
CREATE INDEX
ANALYZE reserva;
ANALYZE
EXPLAIN ANALYZE
SELECT * FROM reserva WHERE sala_id = 10;
                                                         QUERY PLAN                                                          
-----------------------------------------------------------------------------------------------------------------------------
 Bitmap Heap Scan on reserva  (cost=6.14..141.43 rows=240 width=50) (actual time=0.058..0.170 rows=240 loops=1)
   Recheck Cond: (sala_id = 10)
   Heap Blocks: exact=129
   ->  Bitmap Index Scan on idx_reserva_sala  (cost=0.00..6.08 rows=240 width=0) (actual time=0.039..0.039 rows=240 loops=1)
         Index Cond: (sala_id = 10)
 Planning Time: 0.134 ms
 Execution Time: 0.194 ms
(7 rows)
```
</details>

## 2. Concorrência: duas sessões simultâneas

Roteiro: `docs/roteiro_concorrencia.sql`. As duas sessões conectadas como `app_reservas`.
A sessão B começou 1,5 s depois da A, tentando a **mesma sala** em horário sobreposto.

**Resultado:**
1. A sessão A criou a reserva (14:00–15:00) e ficou 4 s **sem dar COMMIT**.
2. A sessão B chamou `pr_criar_reserva` (14:30–15:30) e **ficou bloqueada** esperando a A.
3. Assim que a A deu `COMMIT`, a B foi liberada e recebeu o erro da constraint
   `sem_conflito_horario`. O `CALL` da B levou **2,4 s**, que foi o tempo de espera.
4. No final, só existe **uma** reserva nesse horário.

### Sessão A
```
Timing is on.
SELECT 'Sessao A inicio: ' || clock_timestamp()::time(0) AS log;
            log            
---------------------------
 Sessao A inicio: 00:19:51
(1 row)

Time: 0.753 ms
BEGIN;
BEGIN
Time: 0.140 ms
CALL pr_criar_reserva(1, 10, '2030-03-10 14:00:00-03', '2030-03-10 15:00:00-03', 5);
CALL
Time: 4.405 ms
SELECT 'Sessao A reservou (sem COMMIT), aguardando 4s: ' || clock_timestamp()::time(0) AS log;
                           log                           
---------------------------------------------------------
 Sessao A reservou (sem COMMIT), aguardando 4s: 00:19:51
(1 row)

Time: 0.151 ms
SELECT pg_sleep(4);
 pg_sleep 
----------
 
(1 row)

Time: 4007.103 ms (00:04.007)
COMMIT;
COMMIT
Time: 1.906 ms
SELECT 'Sessao A COMMIT: ' || clock_timestamp()::time(0) AS log;
            log            
---------------------------
 Sessao A COMMIT: 00:19:55
(1 row)

Time: 0.290 ms
```

### Sessão B
```
Timing is on.
SELECT 'Sessao B tentando reservar: ' || clock_timestamp()::time(0) AS log;
                 log                  
--------------------------------------
 Sessao B tentando reservar: 00:19:53
(1 row)

Time: 0.629 ms
BEGIN;
BEGIN
Time: 0.129 ms
CALL pr_criar_reserva(1, 20, '2030-03-10 14:30:00-03', '2030-03-10 15:30:00-03', 5);
Time: 2431.130 ms (00:02.431)
ROLLBACK;
ERROR:  conflicting key value violates exclusion constraint "sem_conflito_horario"
DETAIL:  Key (sala_id, periodo)=(1, ["2030-03-10 17:30:00+00","2030-03-10 18:30:00+00")) conflicts with existing key (sala_id, periodo)=(1, ["2030-03-10 17:00:00+00","2030-03-10 18:00:00+00")).
CONTEXT:  SQL statement "INSERT INTO reserva (sala_id, usuario_id, periodo, qtd_participantes, status)
    VALUES (p_sala_id, p_usuario_id, tstzrange(p_inicio, p_fim, '[)'), p_qtd_participantes, 'ATIVA')"
PL/pgSQL function pr_criar_reserva(integer,integer,timestamp with time zone,timestamp with time zone,integer) line 32 at SQL statement
ROLLBACK
Time: 0.160 ms
SELECT 'Sessao B terminou: ' || clock_timestamp()::time(0) AS log;
             log             
-----------------------------
 Sessao B terminou: 00:19:55
(1 row)

Time: 0.219 ms
```

### Conferência
```
reserva_id | usuario_nome |      hora_inicio       |        hora_fim        
------------+--------------+------------------------+------------------------
      12001 | Usuario 10   | 2030-03-10 17:00:00+00 | 2030-03-10 18:00:00+00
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
 Usuario 445 |             25 |       1
 Usuario 475 |             23 |       2
 Usuario 637 |             23 |       2
 Usuario 435 |             22 |       3
 Usuario 902 |             22 |       3
 Usuario 116 |             21 |       4
 ...
```

**2. CTE: Salas com ocupação acima da média geral** — (24 rows)

```
  nome   | total_horas 
---------+-------------
 Sala 1  |      402.50
 Sala 4  |      417.75
 Sala 5  |      412.25
 Sala 6  |      416.00
 Sala 7  |      413.75
 Sala 8  |      403.75
 ...
```

**3. Subconsulta no HAVING: Usuários que reservaram no Bloco A** — (48 rows)

```
    nome     | qtd 
-------------+-----
 Usuario 638 |   7
 Usuario 876 |   7
 Usuario 802 |   7
 Usuario 315 |   6
 Usuario 143 |   6
 Usuario 498 |   6
 ...
```

**4. GROUP BY + ROLLUP: Totalizador por tipo de usuário e status** — (10 rows)

```
   tipo    |  status   | total 
-----------+-----------+-------
           |           | 12000
 PROFESSOR | CANCELADA |   194
 PROFESSOR | ATIVA     |  3860
 ADMIN     | CANCELADA |   188
 ALUNO     | ATIVA     |  3814
 ALUNO     | CANCELADA |   206
 ...
```

**5. Subconsulta Correlacionada: Última reserva realizada por usuário** — (1000 rows)

```
     nome     |     ultima_reserva     
--------------+------------------------
 Usuario 1    | 2026-05-03 18:00:00+00
 Usuario 2    | 2026-01-12 07:00:00+00
 Usuario 3    | 2026-01-24 07:00:00+00
 Usuario 4    | 2026-02-14 11:00:00+00
 Usuario 5    | 2026-04-03 20:00:00+00
 Usuario 6    | 2026-05-12 22:00:00+00
 ...
```
