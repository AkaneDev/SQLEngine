-- ============================================================
-- SQL Game Engine: Rotating 3D Cube
-- 32x32 RGB332 wireframe cube
-- ============================================================

UPDATE engine_settings SET fps = 0;

-- FRAMEBUFFER
CREATE TABLE IF NOT EXISTS framebuffer (
    x INTEGER,
    y INTEGER,
    pixel INTEGER DEFAULT 0,
    PRIMARY KEY (x, y)
);

-- ANIMATION STATE
CREATE TABLE IF NOT EXISTS cube_state (
    frame INTEGER NOT NULL
);

INSERT INTO cube_state(frame)
SELECT 0
WHERE NOT EXISTS (SELECT 1 FROM cube_state);

-- CUBE VERTICES
CREATE TABLE IF NOT EXISTS cube_vertices (
    id INTEGER PRIMARY KEY,
    x REAL,
    y REAL,
    z REAL
);

INSERT OR IGNORE INTO cube_vertices VALUES
    (0, -1, -1, -1),
    (1,  1, -1, -1),
    (2,  1,  1, -1),
    (3, -1,  1, -1),
    (4, -1, -1,  1),
    (5,  1, -1,  1),
    (6,  1,  1,  1),
    (7, -1,  1,  1);

-- CUBE EDGES
CREATE TABLE IF NOT EXISTS cube_edges (
    id INTEGER PRIMARY KEY,
    a INTEGER,
    b INTEGER,
    pixel INTEGER
);

INSERT OR IGNORE INTO cube_edges VALUES
    -- First face: red
    (0, 0, 1, 224),
    (1, 1, 2, 224),
    (2, 2, 3, 224),
    (3, 3, 0, 224),

    -- Opposite face: green
    (4, 4, 5, 28),
    (5, 5, 6, 28),
    (6, 6, 7, 28),
    (7, 7, 4, 28),

    -- Connecting edges: white
    (8, 0, 4, 255),
    (9, 1, 5, 255),
    (10, 2, 6, 255),
    (11, 3, 7, 255);

-- ENSURE FRAMEBUFFER IS POPULATED
WITH RECURSIVE
    xs(x) AS (
        SELECT 0
        UNION ALL
        SELECT x + 1 FROM xs WHERE x < 31
    ),
    ys(y) AS (
        SELECT 0
        UNION ALL
        SELECT y + 1 FROM ys WHERE y < 31
    )
INSERT OR IGNORE INTO framebuffer(x, y, pixel)
SELECT xs.x, ys.y, 0
FROM xs CROSS JOIN ys;

-- CLEAR FRAME
UPDATE framebuffer SET pixel = 0;

-- ============================================================
-- ROTATE, PROJECT AND RASTERISE
-- ============================================================

WITH RECURSIVE

-- Animation angles
angles AS (
    SELECT
        frame,
        frame * 0.045 AS ax,
        frame * 0.031 AS ay,
        frame * 0.023 AS az
    FROM cube_state
),

-- Rotation around X
rot_x AS (
    SELECT
        v.id,
        v.x,
        v.y * cos(a.ax) - v.z * sin(a.ax) AS y,
        v.y * sin(a.ax) + v.z * cos(a.ax) AS z,
        a.ay,
        a.az
    FROM cube_vertices v
    CROSS JOIN angles a
),

-- Rotation around Y
rot_y AS (
    SELECT
        id,
        x * cos(ay) + z * sin(ay) AS x,
        y,
        -x * sin(ay) + z * cos(ay) AS z,
        az
    FROM rot_x
),

-- Rotation around Z
rot_z AS (
    SELECT
        id,
        x * cos(az) - y * sin(az) AS x,
        x * sin(az) + y * cos(az) AS y,
        z
    FROM rot_y
),

-- Perspective projection
projected AS (
    SELECT
        id,
        ROUND(16 + x * (11.0 / (z + 4.0))) AS sx,
        ROUND(16 - y * (11.0 / (z + 4.0))) AS sy
    FROM rot_z
),

-- Calculate line segments
segments AS (
    SELECT
        e.pixel,
        p1.sx AS x0,
        p1.sy AS y0,
        p2.sx - p1.sx AS dx,
        p2.sy - p1.sy AS dy,
        MAX(
            ABS(p2.sx - p1.sx),
            ABS(p2.sy - p1.sy)
        ) AS steps
    FROM cube_edges e
    JOIN projected p1 ON p1.id = e.a
    JOIN projected p2 ON p2.id = e.b
),

-- Rasterise every edge
lines(pixel, x0, y0, dx, dy, steps, i) AS (
    SELECT pixel, x0, y0, dx, dy, steps, 0
    FROM segments

    UNION ALL

    SELECT
        pixel,
        x0,
        y0,
        dx,
        dy,
        steps,
        i + 1
    FROM lines
    WHERE i < steps
)

-- Write pixels to framebuffer
INSERT OR REPLACE INTO framebuffer(x, y, pixel)
SELECT
    ROUND(x0 + dx * 1.0 * i / steps),
    ROUND(y0 + dy * 1.0 * i / steps),
    pixel
FROM lines
WHERE
    steps > 0
    AND ROUND(x0 + dx * 1.0 * i / steps) BETWEEN 0 AND 31
    AND ROUND(y0 + dy * 1.0 * i / steps) BETWEEN 0 AND 31;

-- ADVANCE ANIMATION
UPDATE cube_state SET frame = frame + 1;
