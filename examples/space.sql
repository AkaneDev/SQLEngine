-- ============================================================
-- SQL SPACE
-- First-person 3D raycast space game
-- 32x32 RGB332 framebuffer
-- ============================================================

-- ENGINE SETTINGS
CREATE TABLE IF NOT EXISTS engine_settings (
                                               id INTEGER PRIMARY KEY CHECK(id = 1),
    fps INTEGER NOT NULL DEFAULT 60
    );

INSERT OR IGNORE INTO engine_settings(id, fps) VALUES(1, 60);

UPDATE engine_settings SET fps = 0;

-- FRAMEBUFFER
CREATE TABLE IF NOT EXISTS framebuffer (
                                           x INTEGER,
                                           y INTEGER,
                                           pixel INTEGER DEFAULT 0,
                                           PRIMARY KEY (x, y)
    );

-- PLAYER
CREATE TABLE IF NOT EXISTS player_state (
                                            id INTEGER PRIMARY KEY CHECK(id = 1),
    x REAL NOT NULL DEFAULT 0,
    y REAL NOT NULL DEFAULT 0
    );

INSERT OR IGNORE INTO player_state(id, x, y)
VALUES(1, 0, 0);

-- GAME STATE
CREATE TABLE IF NOT EXISTS game_state (
                                          id INTEGER PRIMARY KEY CHECK(id = 1),
    frame INTEGER NOT NULL DEFAULT 0,
    score INTEGER NOT NULL DEFAULT 0
    );

INSERT OR IGNORE INTO game_state(id, frame, score)
VALUES(1, 0, 0);

-- ASTEROIDS
CREATE TABLE IF NOT EXISTS asteroids (
                                         id INTEGER PRIMARY KEY,
                                         x REAL NOT NULL,
                                         y REAL NOT NULL,
                                         z REAL NOT NULL,
                                         radius REAL NOT NULL,
                                         pixel INTEGER NOT NULL
);

INSERT OR IGNORE INTO asteroids VALUES
    (1, -1.5,  0.5,  5.0, 0.65, 224),
    (2,  1.5, -0.5,  7.0, 0.75,  28),
    (3,  0.0,  1.5,  9.0, 0.85, 236),
    (4, -2.0, -1.0, 11.0, 0.80,  31),
    (5,  2.0,  1.0, 13.0, 0.90, 224),
    (6,  0.5, -1.5, 15.0, 0.70,  28),
    (7, -1.0,  2.0, 17.0, 0.90, 236);

-- CREATE FRAMEBUFFER PIXELS
WITH RECURSIVE
    pixels(n) AS (
        SELECT 0
        UNION ALL
        SELECT n + 1 FROM pixels WHERE n < 1023
    )
INSERT OR IGNORE INTO framebuffer(x, y, pixel)
SELECT n % 32, n / 32, 0
FROM pixels;

-- ============================================================
-- INPUT
-- ============================================================

-- A / D: horizontal movement
-- W / S: vertical movement

UPDATE player_state
SET
    x = MAX(-2.5, MIN(2.5,
                      x +
                      CASE
                          WHEN EXISTS (SELECT 1 FROM input_events WHERE event = 'L')
                              THEN -0.18
                          WHEN EXISTS (SELECT 1 FROM input_events WHERE event = 'R')
                              THEN  0.18
                          ELSE 0
                          END
                  )),
    y = MAX(-2.5, MIN(2.5,
                      y +
                      CASE
                          WHEN EXISTS (SELECT 1 FROM input_events WHERE event = 'U')
                              THEN  0.18
                          WHEN EXISTS (SELECT 1 FROM input_events WHERE event = 'D')
                              THEN -0.18
                          ELSE 0
                          END
                  ))
WHERE id = 1;

-- ============================================================
-- CLEAR FRAME
-- ============================================================

UPDATE framebuffer SET pixel = 0;

-- ============================================================
-- STARFIELD
-- ============================================================

UPDATE framebuffer
SET pixel =
        CASE
            WHEN (x * 17 + y * 31 + x * y * 7) % 113 = 0
            THEN 255
            WHEN (x * 13 + y * 19 + x * y * 3) % 157 = 0
            THEN 31
            ELSE 0
            END;

-- ============================================================
-- RAYCASTING
-- ============================================================

WITH RECURSIVE

-- Generate every screen coordinate
pixels(n) AS (
    SELECT 0
    UNION ALL
    SELECT n + 1 FROM pixels WHERE n < 1023
),

-- Camera rays
rays AS (
    SELECT
        n % 32 AS sx,
    n / 32 AS sy,

    (n % 32 - 15.5) / 20.0 AS dx,
    (15.5 - n / 32) / 20.0 AS dy,

    1.0 AS dz
FROM pixels
    ),

-- Move asteroid coordinates relative to camera
    objects AS (
SELECT
    a.id,
    a.x - p.x AS ox,
    a.y - p.y AS oy,
    a.z AS oz,
    a.radius,
    a.pixel
FROM asteroids a
    CROSS JOIN player_state p
    ),

-- Calculate ray/sphere intersection terms
    intersection_terms AS (
SELECT
    r.sx,
    r.sy,
    o.id,
    o.pixel,
    o.radius,
    o.oz,

    r.dx * o.ox +
    r.dy * o.oy +
    r.dz * o.oz AS b,

    r.dx * r.dx +
    r.dy * r.dy +
    r.dz * r.dz AS a,

    o.ox * o.ox +
    o.oy * o.oy +
    o.oz * o.oz -
    o.radius * o.radius AS c

FROM rays r
    CROSS JOIN objects o
    ),

-- Calculate discriminant
    intersections AS (
SELECT
    *,
    b * b - a * c AS discriminant
FROM intersection_terms
    ),

-- Find actual intersections
    hits AS (
SELECT
    sx,
    sy,
    id,
    pixel,

    (b - sqrt(discriminant)) / a AS distance,

    (
    (b - sqrt(discriminant)) / a - oz
    ) / radius AS normal_z

FROM intersections
WHERE discriminant >= 0
  AND (b - sqrt(discriminant)) / a > 0
    ),

-- Find closest visible asteroid per pixel
    nearest AS (
SELECT
    sx,
    sy,
    MIN(distance) AS distance
FROM hits
GROUP BY sx, sy
    ),

-- Apply simple surface lighting
    shaded AS (
SELECT
    h.sx,
    h.sy,

    CASE
    WHEN h.normal_z > 0.65
    THEN h.pixel

    WHEN h.normal_z > 0.1
    THEN CAST(h.pixel * 0.75 AS INTEGER)

    ELSE CAST(h.pixel * 0.45 AS INTEGER)
    END AS colour

FROM hits h
    JOIN nearest n
ON n.sx = h.sx
    AND n.sy = h.sy
    AND n.distance = h.distance
    )

-- Draw visible asteroid pixels
INSERT OR REPLACE INTO framebuffer(x, y, pixel)
SELECT sx, sy, colour
FROM shaded;

-- ============================================================
-- MOVE ASTEROIDS
-- ============================================================

-- Asteroids approach the camera
UPDATE asteroids
SET z = z - 0.10;

-- Recycle asteroids that pass the camera
UPDATE asteroids
SET
    z = 14.0 + (id % 4) * 1.3,

    x = (
        ((id * 7 + (SELECT frame FROM game_state) * 3) % 13) - 6
    ) * 0.32,

    y = (
    ((id * 5 + (SELECT frame FROM game_state) * 2) % 9) - 4
    ) * 0.28

WHERE z < 1.5;

-- ============================================================
-- ADVANCE GAME
-- ============================================================

UPDATE game_state
SET frame = frame + 1
WHERE id = 1;