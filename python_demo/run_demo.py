"""Generate one classroom menu and print the rows read back from SQLite."""

from database import DATABASE_PATH, list_menu_dishes, save_menu


# 初次练习可以把 2 改成 4，再运行一次并观察输出。
PEOPLE = 2
MENU_KEY = 'classroom-dinner'
TITLE = '家常晚餐'
RECIPES = (
    ('rice', '米饭'),
    ('egg', '番茄炒蛋'),
    ('greens', '清炒青菜'),
)


def prepare_demo(path=DATABASE_PATH):
    save_menu(
        path,
        RECIPES,
        menu_key=MENU_KEY,
        title=TITLE,
        people=PEOPLE,
        dish_ids=[dish_id for dish_id, _ in RECIPES],
    )


def main():
    prepare_demo()
    rows = list_menu_dishes(DATABASE_PATH)
    print(f'数据库文件  {DATABASE_PATH}')
    print(f'写入成功  {TITLE} · {PEOPLE} 人份')
    print('从 SQLite 查询到的菜单明细')
    for row in rows:
        print(f'  {row["serve_order"]}. {row["dish_name"]}（{row["people"]} 人份）')
    print(f'共查到 {len(rows)} 道菜。')


if __name__ == '__main__':
    main()
