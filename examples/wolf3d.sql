-- ============================================================
-- SQL GAME ENGINE
-- WOLF3D-STYLE RAYCASTER
-- 32x32 RGB332
-- ============================================================

-- ENGINE SETTINGS
CREATE TABLE IF NOT EXISTS engine_settings (
                                               id INTEGER PRIMARY KEY CHECK(id = 1),
    fps INTEGER NOT NULL DEFAULT 60
    );

INSERT OR IGNORE INTO engine_settings(id, fps)
VALUES (1, 60);

UPDATE engine_settings SET fps = 0;

-- ============================================================
-- FRAMEBUFFER
-- ============================================================

CREATE TABLE IF NOT EXISTS framebuffer (
                                           x INTEGER,
                                           y INTEGER,
                                           pixel INTEGER DEFAULT 0,
                                           PRIMARY KEY (x, y)
    );

WITH RECURSIVE pixels(n) AS (
    SELECT 0
    UNION ALL
    SELECT n + 1 FROM pixels WHERE n < 1023
)
INSERT OR IGNORE INTO framebuffer(x, y, pixel)
SELECT n % 32, n / 32, 0
FROM pixels;

-- ============================================================
-- WORLD MAP
-- ============================================================

CREATE TABLE IF NOT EXISTS world_map (
                                         mx INTEGER,
                                         my INTEGER,
                                         solid INTEGER DEFAULT 0,
                                         colour INTEGER DEFAULT 224,
                                         PRIMARY KEY (mx, my)
    );

-- Generate a 16x16 map with solid outer walls.
WITH RECURSIVE cells(n) AS (
    SELECT 0
    UNION ALL
    SELECT n + 1 FROM cells WHERE n < 255
)
INSERT OR IGNORE INTO world_map(mx, my, solid, colour)
SELECT
    n % 16,
    n / 16,

    CASE
        WHEN n % 16 = 0 OR n % 16 = 15
          OR n / 16 = 0 OR n / 16 = 15
        THEN 1
        ELSE 0
END,

    CASE
        WHEN (n % 16 + n / 16) % 4 = 0 THEN 224
        WHEN (n % 16 + n / 16) % 4 = 1 THEN 236
        WHEN (n % 16 + n / 16) % 4 = 2 THEN 28
        ELSE 31
END

FROM cells;

-- Interior walls

-- Long wall on the eastern side
UPDATE world_map
SET solid = 1, colour = 224
WHERE mx = 6 AND my BETWEEN 2 AND 8;

UPDATE world_map
SET solid = 1, colour = 224
WHERE mx = 6 AND my BETWEEN 11 AND 13;

-- Northern wall
UPDATE world_map
SET solid = 1, colour = 28
WHERE my = 4 AND mx BETWEEN 8 AND 13;

-- Central wall
UPDATE world_map
SET solid = 1, colour = 236
WHERE mx = 10 AND my BETWEEN 5 AND 11;

-- Western wall
UPDATE world_map
SET solid = 1, colour = 31
WHERE mx = 3 AND my BETWEEN 8 AND 12;

-- Small room
UPDATE world_map
SET solid = 1, colour = 252
WHERE my = 12 AND mx BETWEEN 8 AND 12;

UPDATE world_map
SET solid = 1, colour = 252
WHERE mx = 12 AND my BETWEEN 9 AND 12;

-- ============================================================
-- PLAYER
-- ============================================================

CREATE TABLE IF NOT EXISTS player_state (
                                            id INTEGER PRIMARY KEY CHECK(id = 1),
    x REAL NOT NULL DEFAULT 2.5,
    y REAL NOT NULL DEFAULT 2.5,
    angle REAL NOT NULL DEFAULT 0
    );

INSERT OR IGNORE INTO player_state(id, x, y, angle)
VALUES (1, 2.5, 2.5, 0);

-- ============================================================
-- INPUT
-- ============================================================

-- A / D rotate
-- W / S move

UPDATE player_state
SET angle = angle +
            CASE
                WHEN EXISTS (
                    SELECT 1 FROM input_events WHERE event = 'L'
                ) THEN -0.10

                WHEN EXISTS (
                    SELECT 1 FROM input_events WHERE event = 'R'
                ) THEN 0.10

                ELSE 0
                END
WHERE id = 1;

-- Forward / backward movement.
-- Check X collision separately to allow wall sliding.

UPDATE player_state
SET x = x +
        CASE
            WHEN EXISTS (
                SELECT 1 FROM input_events WHERE event = 'U'
            ) THEN cos(angle) * 0.12

            WHEN EXISTS (
                SELECT 1 FROM input_events WHERE event = 'D'
            ) THEN -cos(angle) * 0.12

            ELSE 0
            END
WHERE id = 1
  AND NOT EXISTS (
    SELECT 1
    FROM world_map
    WHERE mx = CAST(
            x +
            CASE
                WHEN EXISTS (
                    SELECT 1 FROM input_events WHERE event = 'U'
                ) THEN cos(angle) * 0.12

                WHEN EXISTS (
                    SELECT 1 FROM input_events WHERE event = 'D'
                ) THEN -cos(angle) * 0.12

                ELSE 0
                END
        AS INTEGER)
      AND my = CAST(y AS INTEGER)
      AND solid = 1
);

-- Y collision

UPDATE player_state
SET y = y +
        CASE
            WHEN EXISTS (
                SELECT 1 FROM input_events WHERE event = 'U'
            ) THEN sin(angle) * 0.12

            WHEN EXISTS (
                SELECT 1 FROM input_events WHERE event = 'D'
            ) THEN -sin(angle) * 0.12

            ELSE 0
            END
WHERE id = 1
  AND NOT EXISTS (
    SELECT 1
    FROM world_map
    WHERE mx = CAST(x AS INTEGER)
      AND my = CAST(
            y +
            CASE
                WHEN EXISTS (
                    SELECT 1 FROM input_events WHERE event = 'U'
                ) THEN sin(angle) * 0.12

                WHEN EXISTS (
                    SELECT 1 FROM input_events WHERE event = 'D'
                ) THEN -sin(angle) * 0.12

                ELSE 0
                END
        AS INTEGER)
      AND solid = 1
);

-- ============================================================
-- CLEAR FRAME
-- ============================================================

UPDATE framebuffer SET pixel = 0;

-- ============================================================
-- RAYCASTER
-- ============================================================

WITH RECURSIVE

-- One ray for each horizontal screen column.
-- Field of view: approximately 63 degrees.

rays AS (
    SELECT
        f.x AS col,

        ((f.x - 15.5) / 32.0) * 1.1 AS offset,

        cos(
                p.angle + ((f.x - 15.5) / 32.0) * 1.1
        ) AS dx,

        sin(
                p.angle + ((f.x - 15.5) / 32.0) * 1.1
        ) AS dy,

        p.x AS start_x,
        p.y AS start_y

    FROM framebuffer f
             CROSS JOIN player_state p
    WHERE f.y = 0
),

-- ============================================================
-- RAY MARCHING
-- ============================================================

-- Each ray advances through the map until it hits a wall.
-- Step size: 0.08 world units.

march(
      col,
      offset,
      dx,
      dy,
      rx,
      ry,
      step,
      hit,
      wall_colour
    ) AS (

    -- Initial ray positions
    SELECT
        col,
        offset,
        dx,
        dy,
        start_x,
        start_y,
        0,
        0,
        0
    FROM rays

    UNION ALL

    -- Advance each ray
    SELECT
        col,
        offset,
        dx,
        dy,

        rx + dx * 0.08,
        ry + dy * 0.08,

        step + 1,

        CASE
            WHEN EXISTS (
                SELECT 1
                FROM world_map
                WHERE mx = CAST(rx + dx * 0.08 AS INTEGER)
                  AND my = CAST(ry + dy * 0.08 AS INTEGER)
                  AND solid = 1
            )
                THEN 1
            ELSE 0
            END,

        COALESCE((
                     SELECT colour
                     FROM world_map
                     WHERE mx = CAST(rx + dx * 0.08 AS INTEGER)
                       AND my = CAST(ry + dy * 0.08 AS INTEGER)
                       AND solid = 1
                 ), 0)

    FROM march
    WHERE hit = 0
      AND step < 200
),

-- ============================================================
-- FIND FIRST WALL HIT
-- ============================================================

first_hits AS (
    SELECT
        col,
        MIN(step) AS first_step
    FROM march
    WHERE hit = 1
    GROUP BY col
),

-- Calculate perpendicular distance to remove fisheye effect.

wall_hits AS (
    SELECT
        m.col,
        m.wall_colour,

        m.step * 0.08 * cos(m.offset) AS distance

    FROM march m
             JOIN first_hits f
                  ON f.col = m.col
                      AND f.first_step = m.step
),

-- ============================================================
-- PROJECT WALLS ONTO SCREEN
-- ============================================================

render_columns AS (
    SELECT
        col,
        wall_colour,
        distance,

        MIN(
                32,
                CAST(24.0 / MAX(distance, 0.1) AS INTEGER)
        ) AS wall_height

    FROM wall_hits
),

projected AS (
    SELECT
        col,
        wall_colour,
        distance,

        MAX(0, 16 - wall_height / 2) AS wall_top,

        MIN(31, 16 + wall_height / 2) AS wall_bottom

    FROM render_columns
)

-- ============================================================
-- DRAW FRAMEBUFFER
-- ============================================================

UPDATE framebuffer

SET pixel = COALESCE(

        (
            SELECT
                CASE

                    -- Wall
                    WHEN framebuffer.y BETWEEN
                        p.wall_top AND p.wall_bottom

                        THEN
                        CASE
                            -- Close walls
                            WHEN p.distance < 3.0
                                THEN p.wall_colour

                            -- Medium distance
                            WHEN p.distance < 6.0
                                THEN CAST(p.wall_colour * 0.75 AS INTEGER)

                            -- Far walls
                            ELSE
                                CAST(p.wall_colour * 0.5 AS INTEGER)
                            END

                    -- Ceiling
                    WHEN framebuffer.y < 16
                        THEN 3

                    -- Floor
                    ELSE
                        CASE
                            WHEN framebuffer.y > 25 THEN 146
                            ELSE 109
                            END

                    END

            FROM projected p
            WHERE p.col = framebuffer.x
        ),

    -- Fallback
        CASE
            WHEN framebuffer.y < 16 THEN 3
            ELSE 146
            END

            );