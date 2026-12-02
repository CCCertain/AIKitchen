CREATE TABLE IF NOT EXISTS recipes (
    dish_id TEXT PRIMARY KEY NOT NULL,
    name TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS menus (
    menu_key TEXT PRIMARY KEY NOT NULL,
    title TEXT NOT NULL,
    people INTEGER NOT NULL CHECK (people BETWEEN 1 AND 20)
);

CREATE TABLE IF NOT EXISTS menu_items (
    menu_key TEXT NOT NULL REFERENCES menus(menu_key) ON DELETE CASCADE,
    dish_id TEXT NOT NULL REFERENCES recipes(dish_id),
    serve_order INTEGER NOT NULL CHECK (serve_order > 0),
    PRIMARY KEY (menu_key, dish_id),
    UNIQUE (menu_key, serve_order)
);
