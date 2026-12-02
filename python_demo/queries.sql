-- 把菜单、菜单明细和菜名关联起来。按菜单内的顺序显示。
SELECT menus.menu_key, menus.title, menus.people,
       menu_items.serve_order, recipes.dish_id, recipes.name AS dish_name
FROM menus
JOIN menu_items ON menus.menu_key = menu_items.menu_key
JOIN recipes ON menu_items.dish_id = recipes.dish_id
ORDER BY menus.menu_key, menu_items.serve_order;
