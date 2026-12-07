-- 1. JOIN + Window Function: Ranking dos usuários que mais reservaram salas
SELECT
    u.nome,
    COUNT(r.id) AS total_reservas,
    DENSE_RANK() OVER (ORDER BY COUNT(r.id) DESC) AS ranking
FROM usuario u
INNER JOIN reserva r ON r.usuario_id = u.id  -- usuario + reservas dele (so quem tem reserva)
GROUP BY u.id, u.nome
ORDER BY total_reservas DESC, u.nome
LIMIT 10;

-- 2. CTE + Subconsulta: Salas com horas reservadas acima da média
WITH horas_por_sala AS (
    SELECT s.nome,
           ROUND(SUM(EXTRACT(EPOCH FROM upper(r.periodo) - lower(r.periodo)) / 3600), 2) AS total_horas
    FROM sala s
    INNER JOIN reserva r ON r.sala_id = s.id  -- sala + reservas dela, para somar as horas
    WHERE r.status = 'ATIVA'
    GROUP BY s.id, s.nome
)
SELECT nome, total_horas
FROM horas_por_sala
WHERE total_horas > (SELECT AVG(total_horas) FROM horas_por_sala);

-- 3. JOIN + GROUP BY/HAVING: Usuários com mais de 5 reservas no Bloco A
SELECT u.nome, COUNT(r.id) AS qtd
FROM usuario u
INNER JOIN reserva r ON r.usuario_id = u.id  -- usuario + reservas dele
INNER JOIN sala s    ON s.id = r.sala_id     -- reserva + sala, para filtrar pela localizacao
WHERE s.localizacao LIKE 'Bloco A%'
GROUP BY u.id, u.nome
HAVING COUNT(r.id) > 5;

-- 4. GROUP BY + ROLLUP: Totalizador por tipo de usuário e status
SELECT u.tipo, r.status, COUNT(r.id) AS total
FROM reserva r
INNER JOIN usuario u ON u.id = r.usuario_id  -- reserva + usuario, para pegar o tipo dele
GROUP BY ROLLUP(u.tipo, r.status);

-- 5. LEFT JOIN: Data da reserva mais recente de cada usuário
SELECT u.nome, MAX(lower(r.periodo)) AS ultima_reserva
FROM usuario u
LEFT JOIN reserva r ON r.usuario_id = u.id  -- usuario + reservas dele (LEFT: quem nunca reservou aparece com NULL)
GROUP BY u.id, u.nome
ORDER BY u.id;
