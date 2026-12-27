# Wechef 六维标签复核

以 reviewed-6dim.csv 查看 501 道菜的复核结果。菜系沿用 mobile/recipe_cuisines.json 的 50 组归属，编号顺序沿用初审包。初审包只作历史记录。

- data/recipe_label_seeds.json 保存初审类别、餐次、口味。data/recipe_labels.py 按具体配方修订。蛋奶可归日常素菜，严格素食还需检查动物性配料及来源不明的高汤。
- data/generate_recipe_tags.py 采用保守的轻食候选名单，剔除加工肉、浓油底料、过油步骤等，再检查单份估值。360 大卡是产品筛选阈值。非减脂餐仅表示未入选。低卡单独按估算值小于 200 大卡筛选。
- data/recipe_energy.py 按食材、用量和份数估算，缺少份数时按类别折算，按十位取整。食材密度来自初审包及项目近似值。499 道低置信、2 道中置信，不能据此精确配餐。优先补录原料克重和实际份数。
- 保留原始 kind 供排程使用。网页与安卓共用 backend/recipe_tags.py。热量通过 caloriesKcal、calorieBasis、calorieConfidence 传递，搜索与推荐历史排除热量文案。

在项目根目录运行 python data/generate_recipe_tags.py 生成 mobile/recipe_tags.json、复核表和安卓快照。提交前验证以下命令。

```
python data/generate_recipe_tags.py --check
python mobile/sync_desktop_assets.py --check
python -m unittest discover -s tests
cd mobile
dart tool/verify_cuisines.dart
flutter test --no-pub test/six_tag_test.dart test/cuisine_recommendation_test.dart
```
