# 知味厨房菜谱库

安卓构建读取 `mobile/assets/recipe_library.json`，导入记录与原有菜谱在运行时合并，保留原有菜谱 ID。搜索、选菜、排程、采购和已保存的做饭计划使用同一个目录。JSON 包含菜品 ID、分类、食材、步骤、原谱链接及授权信息。每一步的厨具、预估占用时间和步骤顺序进入排程器。公众号、小红书等示例配图未随包分发。

## 两种数据来源

- HowToCook 的菜谱文本按原项目 Unlicense 使用，链接到导入的 Git 修订。整理时保留原谱用量。
- Wikibooks Cookbook 的菜谱正文经清理后保留英文，随条目提供原修订链接与 CC BY-SA 4.0 许可。作者名单可由该页历史查看。对菜谱文字的调整包括清理标记和步骤提取。此菜谱集合内的相关改编文字采用 CC BY-SA 4.0。
- 知味厨房编写的宫保鸡丁和水煮牛肉增加了按人数换算的用量、火候、状态判断及原创示意图。图片用于示意做法。

批量占用时间按原谱标注或操作类别估算，全部条目均执行结构和资源检查。逐菜试做和精校需要继续积累实测记录。未标份量按原谱展示，未标价格的菜不参与明确预算下的自动推荐。手动选择仍可排程。

## 重新生成

1. 下载 HowToCook 的 `dishes` 目录并保留对应 Git 修订。运行 `python data/fetch_wikibooks_recipes.py --output <公开修订JSONL>` 下载 Wikibooks 公开修订。
2. 从项目根目录运行 `python data/import_recipes.py --howtocook <仓库目录> --wikibooks <公开修订JSONL> --featured data/featured_recipes.json --output mobile/assets/recipe_library.json`。
3. 在 `mobile` 目录运行 `flutter test test/recipe_library_test.dart`。保留已发布菜品的 ID，以继续读取已有收藏和日历计划。

参考源见 [HowToCook 授权](https://github.com/Anduin2017/HowToCook/blob/master/LICENSE)、[Wikibooks 菜谱](https://en.wikibooks.org/wiki/Category:Recipes)和[维基媒体许可条款](https://foundation.wikimedia.org/wiki/Policy:Terms_of_Use#7._Licensing_of_Content)。

## 步骤图与份量

由步骤动作选择对应的洗切、调汁、煮、炒、蒸、烤等示意图。同一种操作共用图片，宫保鸡丁和水煮牛肉配有各自的图。国际菜谱的中文菜名、食材、步骤以及国家或地区存放在 `mobile/assets/recipe_localizations.json`。产地优先参考 Wikibooks 菜系分类，只有地区依据时显示地区，缺少依据时显示未注明。英语原文和用量数据仍来自原菜谱，译文由本地模型生成并进行数字和单位核对。中文译文采用原文相同的 CC BY-SA 4.0 许可。

`mobile/assets/recipe_covers.json` 保存配图来源及许可。Wikimedia Commons 原菜谱配图已缩放，客户端在详情展示署名和许可。部分常用菜有 AI 成品示意。缺少菜品专属图时，使用带标注的操作示意图。

换算基于菜谱原方份数或用户保存的原方人数，支持分数、区间和原单位。未标数字的用量保持原方写法。专属图解中的 `{{5:mL}}` 等显式标记随人数变化。制作时间、温度和切配尺寸照原方展示。
