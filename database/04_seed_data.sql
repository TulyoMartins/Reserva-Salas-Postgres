-- Carga Base de Usuários e Salas
INSERT INTO usuario (nome, email, tipo)
SELECT 
    'Usuario ' || i,
    'usuario' || i || '@instituicao.edu.br',
    (ARRAY['ALUNO', 'PROFESSOR', 'ADMIN'])[floor(random() * 3 + 1)]::enum_tipo_usuario
FROM generate_series(1, 1000) s(i);

INSERT INTO sala (nome, capacidade, localizacao)
SELECT 
    'Sala ' || i,
    floor(random() * 50 + 10)::int,
    'Bloco ' || (ARRAY['A', 'B', 'C', 'D'])[floor(random() * 4 + 1)]
FROM generate_series(1, 50) s(i);

INSERT INTO recurso (nome, descricao) VALUES
('Projetor 4K', 'Projetor de alta definição'),
('Computadores i7', '20 computadores de alto desempenho'),
('Ar Condicionado', 'Climatização central');

-- Recursos de cada sala (N:N): todas tem ar condicionado, salas pares tem projetor
-- e salas multiplas de 5 sao laboratorios com computadores
INSERT INTO sala_recurso (sala_id, recurso_id, quantidade)
SELECT s.id, r.id,
       CASE WHEN r.nome = 'Computadores i7' THEN 20 ELSE 1 END
FROM sala s
JOIN recurso r ON r.nome = 'Ar Condicionado'
              OR (r.nome = 'Projetor 4K' AND s.id % 2 = 0)
              OR (r.nome = 'Computadores i7' AND s.id % 5 = 0);

-- Carga Massiva (+10.000 Reservas sem sobreposição)
-- Cada sala recebe uma reserva a cada 50 horas (i % 50), entao reservas da mesma
-- sala nunca se sobrepoem, mesmo com duracao aleatoria de 30 a 180 minutos.
-- Usuario e duracao aleatorios geram dados variados para as consultas analiticas.
INSERT INTO reserva (sala_id, usuario_id, periodo, qtd_participantes, status)
SELECT
    (i % 50) + 1 AS sala_id,
    floor(random() * 1000 + 1)::int AS usuario_id,
    tstzrange(
        inicio,
        inicio + ((30 + floor(random() * 11) * 15) || ' minutes')::interval,  -- 30 a 180 min
        '[)'
    ),
    floor(random() * 10 + 1)::int,  -- 1 a 10 participantes (menor sala comporta 10)
    'ATIVA'
FROM generate_series(1, 12000) s(i)
CROSS JOIN LATERAL (
    SELECT '2025-01-01 08:00:00+00'::timestamptz + (i || ' hours')::interval AS inicio
) t;

-- Algumas reservas canceladas, para o ROLLUP por status e a auditoria terem variedade
UPDATE reserva SET status = 'CANCELADA' WHERE random() < 0.05;  -- ~5% canceladas

-- A materialized view foi criada (03_views.sql) antes da carga: atualiza para incluir os dados
REFRESH MATERIALIZED VIEW mv_ocupacao_mensal;
