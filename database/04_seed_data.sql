-- =====================================================================
-- Carga de dados
-- Personagens de Naruto e Dragon Ball como usuarios, salas com nomes do
-- Flamengo, Naruto e Dragon Ball, e o restante gerado com generate_series.
-- =====================================================================

-- ---------------------------------------------------------------------
-- USUARIOS: 12 personagens (IDs 1 a 12) + 988 gerados = 1.000
-- ---------------------------------------------------------------------
INSERT INTO usuario (nome, email, tipo) VALUES
-- Naruto (Vila da Folha)
('Naruto Uzumaki',  'naruto@konoha.edu.br',      'ALUNO'),
('Sasuke Uchiha',   'sasuke@konoha.edu.br',      'ALUNO'),
('Sakura Haruno',   'sakura@konoha.edu.br',      'ALUNO'),
('Kakashi Hatake',  'kakashi@konoha.edu.br',     'PROFESSOR'),   -- o sensei do Time 7
('Iruka Umino',     'iruka@konoha.edu.br',       'PROFESSOR'),
('Tsunade Senju',   'hokage@konoha.edu.br',      'ADMIN'),       -- a Hokage administra tudo
-- Dragon Ball
('Son Goku',        'goku@kamehouse.edu.br',     'ALUNO'),
('Vegeta',          'vegeta@capsulecorp.edu.br', 'ALUNO'),
('Son Gohan',       'gohan@kamehouse.edu.br',    'ALUNO'),
('Mestre Kame',     'kame@kamehouse.edu.br',     'PROFESSOR'),   -- Mestre Kame ensina o Kamehameha
('Piccolo',         'piccolo@namekusei.edu.br',  'PROFESSOR'),
('Bulma',           'bulma@capsulecorp.edu.br',  'ADMIN');       -- dona da Capsule Corp

INSERT INTO usuario (nome, email, tipo)
SELECT
    'Usuario ' || i,
    'usuario' || i || '@instituicao.edu.br',
    (ARRAY['ALUNO', 'PROFESSOR', 'ADMIN'])[floor(random() * 3 + 1)]::enum_tipo_usuario
FROM generate_series(13, 1000) s(i);

-- ---------------------------------------------------------------------
-- SALAS: 10 temáticas (IDs 1 a 10) + 40 geradas = 50
-- ---------------------------------------------------------------------
INSERT INTO sala (nome, capacidade, localizacao) VALUES
-- Flamengo
('Sala Maracanã',               59, 'Bloco A'),   -- a maior sala, como o estádio
('Sala Gávea',                  40, 'Bloco A'),
('Sala Ninho do Urubu',         30, 'Bloco A'),
-- Naruto
('Sala Konoha',                 35, 'Bloco B'),
('Laboratório Hokage',          20, 'Bloco B'),
('Sala Akatsuki',               10, 'Bloco B'),   -- a Akatsuki tinha só 10 membros
-- Dragon Ball
('Sala Kame House',             15, 'Bloco C'),
('Sala Capsule Corp',           45, 'Bloco C'),
('Sala Namekusei',              25, 'Bloco C'),
('Laboratório Câmara do Tempo',  2, 'Bloco C');   -- na Sala do Espírito e do Tempo só entram 2

INSERT INTO sala (nome, capacidade, localizacao)
SELECT
    'Sala ' || i,
    floor(random() * 50 + 10)::int,
    'Bloco ' || (ARRAY['A', 'B', 'C', 'D'])[floor(random() * 4 + 1)]
FROM generate_series(11, 50) s(i);

-- ---------------------------------------------------------------------
-- RECURSOS e SALA_RECURSO (N:N)
-- ---------------------------------------------------------------------
INSERT INTO recurso (nome, descricao) VALUES
('Projetor 4K',       'Projetor de alta definição'),
('Computadores i7',   '20 computadores de alto desempenho'),
('Ar Condicionado',   'Climatização central'),
('Telão Rubro-Negro', 'Telão de 85 polegadas para apresentações (e para os jogos do Mengão)');

-- Todas as salas tem ar condicionado, salas pares tem projetor, salas multiplas
-- de 5 sao laboratorios com computadores e as salas do Flamengo tem o telao
INSERT INTO sala_recurso (sala_id, recurso_id, quantidade)
SELECT s.id, r.id,
       CASE WHEN r.nome = 'Computadores i7' THEN 20 ELSE 1 END
FROM sala s
-- sala + recursos que ela deve ter, conforme as regras acima
INNER JOIN recurso r ON r.nome = 'Ar Condicionado'
              OR (r.nome = 'Projetor 4K'       AND s.id % 2 = 0)
              OR (r.nome = 'Computadores i7'   AND s.id % 5 = 0)
              OR (r.nome = 'Telão Rubro-Negro' AND s.id IN (1, 2, 3));

-- ---------------------------------------------------------------------
-- Carga Massiva (+10.000 Reservas sem sobreposição)
-- Cada sala recebe uma reserva a cada 50 horas (i % 50), entao reservas da mesma
-- sala nunca se sobrepoem, mesmo com duracao aleatoria de 30 a 180 minutos.
-- Usuario e duracao aleatorios geram dados variados para as consultas analiticas.
-- ---------------------------------------------------------------------
INSERT INTO reserva (sala_id, usuario_id, periodo, qtd_participantes, status)
SELECT
    s.id AS sala_id,
    floor(random() * 1000 + 1)::int AS usuario_id,
    tstzrange(
        '2025-01-01 08:00:00+00'::timestamptz + g.i * INTERVAL '1 hour',                -- inicio: 1 hora a mais a cada reserva
        '2025-01-01 08:00:00+00'::timestamptz + g.i * INTERVAL '1 hour'
            + (30 + floor(random() * 11) * 15) * INTERVAL '1 minute',                    -- fim: inicio + 30 a 180 min
        '[)'
    ),
    floor(random() * LEAST(10, s.capacidade) + 1)::int,  -- nunca passa da capacidade da sala
    'ATIVA'
FROM generate_series(1, 12000) g(i)
INNER JOIN sala s ON s.id = (g.i % 50) + 1;  -- numero gerado + sala (1 a 50), para usar a capacidade dela

-- Algumas reservas canceladas, para o ROLLUP por status e a auditoria terem variedade
UPDATE reserva SET status = 'CANCELADA' WHERE random() < 0.05;  -- ~5% canceladas

-- A materialized view foi criada (03_views.sql) antes da carga: atualiza para incluir os dados
REFRESH MATERIALIZED VIEW mv_ocupacao_mensal;
