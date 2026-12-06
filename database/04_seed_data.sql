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
INSERT INTO reserva (sala_id, usuario_id, periodo, status)
SELECT 
    (i % 50) + 1 AS sala_id,
    (i % 1000) + 1 AS usuario_id,
    tstzrange(
        '2025-01-01 08:00:00+00'::timestamptz + (i || ' hours')::interval,
        '2025-01-01 08:50:00+00'::timestamptz + (i || ' hours')::interval,
        '[)'
    ),
    'ATIVA'
FROM generate_series(1, 12000) s(i);

-- A materialized view foi criada (03_views.sql) antes da carga: atualiza para incluir os dados
REFRESH MATERIALIZED VIEW mv_ocupacao_mensal;
