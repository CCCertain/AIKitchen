"""Server-side retrieval over the published catalog for mobile AI menu proposals.

Mobile sends meal constraints only (`mode: "catalog"`). Retrieval runs here over the
same 501 published recipes used by the app, so the model sees a diverse pool drawn
from the whole catalog instead of 26 device-scored candidates.
"""

import json
from functools import lru_cache
from pathlib import Path
import re

def _default_catalog_path():
    here = Path(__file__).resolve()
    for parent in here.parents:
        candidate = parent / "data" / "published_recipes.json"
        if candidate.is_file():
            return candidate
    return here.parents[1] / "data" / "published_recipes.json"


CATALOG_PATH = _default_catalog_path()
POOL_SIZE = 48
MAX_PRIMARY_IN_POOL = 4
STAPLE_FOOD_TYPES = ("rice", "noodle", "dough", "congee", "coarse")
STAPLE_TYPE_VALUES = (*STAPLE_FOOD_TYPES, "none")
STAPLE_TYPE_LABELS = {
    "rice": "米饭",
    "noodle": "面条/粉",
    "dough": "面点",
    "congee": "粥",
    "coarse": "杂粮粗粮",
    "none": "不要主食",
}
STAPLE_POOL_QUOTA = 12
_STAPLE_POWDER = re.compile(r"粉|米线|河粉|米粉|凉皮|凉粉|拉条子")
_NOT_NOODLE_NOUN = re.compile(r"饼|包|饺|馒头|花卷|面包|烧饼|锅贴")
_STAPLE_QUERY_WORDS = (
    "饺子", "水饺", "蒸饺", "煎饺", "馄饨", "抄手", "扁肉", "烧卖", "包子", "馒头",
    "花卷", "汤圆", "馅饼", "煎饼", "手抓饼", "三明治", "蛋炒饭", "炒饭", "煲仔饭",
    "焖饭", "盖饭", "拌饭", "咖喱饭", "汤面", "拌面", "凉面", "冷面", "炸酱面",
    "热干面", "牛肉面", "荞麦面", "挂面", "拉面", "意面", "意大利面", "米粉", "米线",
    "河粉", "螺蛳粉", "酸辣粉", "凉皮", "小米粥", "白粥", "粥", "玉米", "燕麦",
)
ROLE_WEIGHTS = (
    ("荤菜", 0.30),
    ("素菜", 0.28),
    ("蛋豆类", 0.14),
    ("汤", 0.10),
    ("主食", 0.12),
    ("其他", 0.06),
)
_NO_SPICY = re.compile(r"不辣|甜椒|彩椒|无辣")
_NEGATION = re.compile(r"(?:不吃|不放|不要|不想吃|不喜欢|不能吃)[^，。；！？,;\s]{1,12}")


class CatalogError(Exception):
    def __init__(self, status, message):
        super().__init__(message)
        self.status = status
        self.message = message


@lru_cache(maxsize=4)
def load_catalog_rows(path=None):
    catalog_path = Path(path) if path else CATALOG_PATH
    try:
        doc = json.loads(catalog_path.read_text(encoding="utf-8"))
        rows = doc.get("recipes") if isinstance(doc, dict) else None
    except (OSError, ValueError):
        rows = None
    if not isinstance(rows, list) or not rows or not all(isinstance(row, dict) for row in rows):
        raise CatalogError(503, "服务端菜谱库暂时不可用。")
    return rows


def _text_list(value, limit=10):
    if not isinstance(value, list):
        return []
    return [item.strip() for item in value[:limit] if isinstance(item, str) and item.strip()]


def _variants(term):
    cleaned = term.strip().lower()
    pair = {"西红柿", "番茄"}
    if cleaned in pair:
        return tuple(sorted(pair))
    return (cleaned,) if cleaned else ()


def _has_term(text, term):
    return any(alias in text for alias in _variants(term))


def _is_spicy(row):
    text = row.get("search_text", "")
    if _NO_SPICY.search(text):
        return False
    return "辣" in text or bool({"香辣", "酸辣", "麻辣"} & set(row.get("tastes", [])))


def _row_excluded(row, term):
    if term == "辣":
        return _is_spicy(row)
    return _has_term(row.get("search_text", ""), term)


def _normalize_locked_candidate(raw):
    name = raw.get("name")
    family = raw.get("family")
    if not isinstance(name, str) or not name.strip() or not isinstance(family, str):
        return None
    ingredients = _text_list(raw.get("ingredient_names"), 8)
    mains = _text_list(raw.get("main_ingredients"), 2)
    tags = _text_list(raw.get("tags"), 8)
    primary = raw.get("primary_ingredient") if isinstance(raw.get("primary_ingredient"), str) else ""
    return {
        "id": raw["id"],
        "name": name.strip()[:60],
        "category": raw.get("category") if isinstance(raw.get("category"), str) else "",
        "course": raw.get("course") if isinstance(raw.get("course"), str) else "",
        "table_role": raw.get("table_role") if isinstance(raw.get("table_role"), str) else "",
        "staple_type": raw.get("staple_type") if raw.get("staple_type") in STAPLE_FOOD_TYPES else None,
        "auto_staple": raw.get("auto_staple") if isinstance(raw.get("auto_staple"), bool) else True,
        "family": family[:60],
        "estimated_minutes": raw.get("estimated_minutes") if type(raw.get("estimated_minutes")) is int else 30,
        "animal_flesh": raw.get("animal_flesh") if isinstance(raw.get("animal_flesh"), bool) else None,
        "egg_dairy": raw.get("egg_dairy") if isinstance(raw.get("egg_dairy"), bool) else None,
        "tags": tags,
        "all_tags": tags,
        "tastes": _text_list(raw.get("tastes"), 5),
        "main_foods_text": "、".join(mains),
        "ingredient_names": ingredients,
        "main_ingredients": mains,
        "primary_ingredient": primary,
        "required_resources": _text_list(raw.get("required_resources"), 16),
        "search_text": (raw.get("search_text") if isinstance(raw.get("search_text"), str) else
                        " ".join([name, *tags, *ingredients, *mains])).lower(),
    }


def _has_resources(row, resources):
    if not isinstance(resources, dict):
        return True
    cook = resources.get("cook")
    if isinstance(cook, list) and not cook:
        return False
    for need in row.get("required_resources", ()):
        available = resources.get(need)
        if not isinstance(available, list) or not available:
            return False
    return True


def row_table_role(row):
    """统一的桌面角色：带“主食”分类/标签的菜一律归主食，避免小米粥被当成汤绕过过滤。"""
    if (
        row.get("table_role") == "主食"
        or row.get("category") == "主食"
        or row.get("kind") == "主食"
        or row.get("id") == "corn"
        or "主食" in (row.get("tags") or ())
        or "主食" in (row.get("all_tags") or ())
    ):
        return "主食"
    role = row.get("table_role")
    return role if isinstance(role, str) and role else str(row.get("category") or "")


def row_staple_type(row):
    """读取菜谱的主食子类型；未预计算字段时按与端侧一致的名称规则推断。"""
    raw = row.get("staple_type")
    if isinstance(raw, str) and raw in STAPLE_FOOD_TYPES:
        return raw
    if row_table_role(row) != "主食":
        return None
    name = str(row.get("name") or "")
    if "粥" in name:
        return "congee"
    if "燕麦" in name and "饼" not in name:
        return "coarse"
    if "饭" in name or "丼" in name:
        return "rice"
    if _STAPLE_POWDER.search(name):
        return "noodle"
    if "面" in name and not _NOT_NOODLE_NOUN.search(name):
        return "noodle"
    if re.search(r"玉米|红薯|紫薯", name):
        return "coarse"
    return "dough"


def _row_is_auto_staple(row):
    if "auto_staple" in row:
        return row.get("auto_staple") is True
    # 单元测试手工构造的候选行未标 auto_staple 时默认可参与自动主食槽。
    return True


def _skip_staple_flag(meal, intent, staple_type):
    if staple_type is not None:
        return staple_type == "none"
    return meal.get("skip_staple") is True or intent.get("skip_staple") is True


def _eligible(row, meal, intent, excluded, staple_type=None, locked_ids=()):
    if not _has_resources(row, meal.get("resources")):
        return False
    meatless = meal.get("meatless") is True or intent.get("meatless") is True
    vegan = meal.get("vegan") is True or intent.get("vegan") is True
    if (meatless or vegan) and row.get("animal_flesh") is not False:
        return False
    if vegan and row.get("egg_dairy") is not False:
        return False
    skip_staple = _skip_staple_flag(meal, intent, staple_type)
    skip_vegetable = meal.get("skip_vegetable") is True or intent.get("skip_vegetable") is True
    is_staple = row_table_role(row) == "主食"
    is_locked = row.get("id") in locked_ids
    if is_staple and not is_locked:
        if staple_type in STAPLE_FOOD_TYPES:
            if row_staple_type(row) != staple_type or not _row_is_auto_staple(row):
                return False
        elif skip_staple:
            return False
    if skip_vegetable and row_table_role(row) == "素菜":
        return False
    return not any(_row_excluded(row, term) for term in excluded)


def _ingredient_text(row):
    return " ".join([*row.get("ingredient_names", []), *row.get("main_ingredients", [])]).lower()


def _score_row(row, context):
    query = context["query"]
    ingredient_text = context["ingredient_text"](row)
    search = row.get("search_text", "")
    name = row["name"].lower()
    score = 0.0
    if len(name) >= 2 and name in query:
        score += 1000
    inc_hits = sum(1 for term in context["include_terms"] if _has_term(ingredient_text, term))
    score += min(inc_hits, 2) * 26
    kw_hits = sum(1 for term in context["keyword_terms"] if _has_term(search, term))
    score += min(kw_hits, 3) * 22
    tastes = set(row.get("tastes", []))
    score += sum(20 for taste in context["taste_terms"] if taste in tastes or _has_term(search, taste))
    if context["wants_spicy"] and _is_spicy(row):
        score += 14
    occasion = context["occasion"]
    if occasion and occasion in row.get("all_tags", row.get("tags", [])):
        score += 10
    pantry_hits = sum(1 for item in context["inventory"] if _has_term(ingredient_text, item))
    # 库存食材只给温和加分：优先用上一两道即可，不能压过整桌搭配。
    score += min(pantry_hits, 2) * 12
    row_id = row["id"]
    if row_id in context["favorites"]:
        score += 14
    if row_id in context["less_liked"] and score < 500:
        score -= 40
    if row_id in context["history_ids"]:
        score += 8
    if row_id in context["recent_ids"]:
        score -= 12
    available = context["available_minutes"]
    if type(available) is int and 0 < available < 180 and row["estimated_minutes"] > available:
        score -= min(30, (row["estimated_minutes"] - available) // 2)
    if row_staple_type(row) is not None:
        score += sum(
            28 for term in context.get("staple_query_terms", ())
            if term in name or term in search
        )
    return score


def _model_candidate(row, budget_cents, people):
    item = {
        "id": row["id"],
        "name": row["name"],
        "category": row.get("category", ""),
        "kind": row.get("category", ""),
        "course": row.get("course", ""),
        "table_role": row_table_role(row),
        "staple_type": row_staple_type(row),
        "family": row["family"],
        "animal_flesh": row.get("animal_flesh"),
        "egg_dairy": row.get("egg_dairy"),
        "main_ingredient": row.get("primary_ingredient", ""),
        "main_foods": list(row.get("main_ingredients", []))[:2],
        "estimated_minutes": row["estimated_minutes"],
        "tags": list(row.get("tags", []))[:8],
        "tastes": list(row.get("tastes", []))[:5],
        "ingredients": list(row.get("ingredient_names", []))[:6],
    }
    if budget_cents is not None:
        item["total_cents"] = row.get("total_cents", row.get("price_for_four", 0) * people * 25)
    return item


def build_catalog_proposal_request(payload, *, catalog_path=None):
    """Validate meal conditions and build (model_meal, model_pool, internal_pool)."""
    meal = payload.get("meal")
    if not isinstance(meal, dict):
        raise CatalogError(400, "用餐信息格式有误。")
    people = meal.get("people")
    dish_count = meal.get("dish_count")
    if type(people) is not int or not 1 <= people <= 16:
        raise CatalogError(400, "用餐人数有误。")
    if dish_count is not None and (type(dish_count) is not int or not 1 <= dish_count <= 8):
        raise CatalogError(400, "菜数有误。")
    locked_raw = meal.get("locked_ids", [])
    if not isinstance(locked_raw, list) or len(locked_raw) > 8 or not all(isinstance(v, str) for v in locked_raw):
        raise CatalogError(400, "保留菜品格式有误。")
    locked_ids = list(dict.fromkeys(locked_raw))
    locked_set = set(locked_ids)
    staple_type = None
    if "staple_type" in meal and meal.get("staple_type") is not None:
        raw_st = meal.get("staple_type")
        if raw_st not in STAPLE_TYPE_VALUES:
            raise CatalogError(400, "主食类型有误。")
        staple_type = raw_st
    locked_candidates = payload.get("locked_candidates", [])
    if locked_candidates is None:
        locked_candidates = []
    if not isinstance(locked_candidates, list) or len(locked_candidates) > 8 or not all(isinstance(r, dict) for r in locked_candidates):
        raise CatalogError(400, "保留菜品摘要格式有误。")

    rows = load_catalog_rows(str(catalog_path) if catalog_path else None)
    by_id = {row["id"]: row for row in rows}
    for raw in locked_candidates:
        if isinstance(raw.get("id"), str) and raw["id"] in locked_ids and raw["id"] not in by_id:
            extra = _normalize_locked_candidate(raw)
            if extra is not None:
                by_id[extra["id"]] = extra

    intent = meal.get("intent") if isinstance(meal.get("intent"), dict) else {}
    excluded = _text_list(meal.get("excluded"), 30)
    if intent.get("spice_level") == "none" and "辣" not in excluded:
        excluded.append("辣")

    eligible = [
        row for row in by_id.values()
        if _eligible(row, meal, intent, excluded, staple_type=staple_type, locked_ids=locked_set)
    ]
    eligible_by_id = {row["id"]: row for row in eligible}
    if any(lid not in eligible_by_id for lid in locked_ids):
        raise CatalogError(422, "保留菜品与当前忌口或厨具条件有冲突。")
    if staple_type in STAPLE_FOOD_TYPES:
        available_non_staples = sum(
            1 for row in eligible if row_table_role(row) != "主食"
        )
        required_non_staples = dish_count if dish_count is not None else 1
        if available_non_staples < required_non_staples:
            raise CatalogError(422, "符合本餐条件的菜和汤数量不足，请减少菜数或调整忌口与主食。")
        has_locked_staple = any(
            lid in eligible_by_id and row_table_role(eligible_by_id[lid]) == "主食"
            for lid in locked_ids
        )
        if not has_locked_staple and not any(
            row_table_role(row) == "主食" and row_staple_type(row) == staple_type
            for row in eligible
        ):
            raise CatalogError(422, f"当前厨具和忌口下没有可用的{STAPLE_TYPE_LABELS[staple_type]}主食。")
    else:
        required_count = dish_count if dish_count is not None else 2
        if len(eligible) < min(required_count, len(rows)):
            raise CatalogError(422, "符合本餐条件的菜谱不足。")

    raw_request = meal.get("request_text") if isinstance(meal.get("request_text"), str) else ""
    query = _NEGATION.sub(" ", raw_request).lower()[:800]
    intent_keywords = [t for t in _text_list(intent.get("keywords"), 8) if t]
    # 库存或食材词不作为菜系做法关键词重复加权。
    include_terms = _text_list(intent.get("include_ingredients"), 8)
    keyword_terms = [t for t in intent_keywords if t not in include_terms]
    inventory = {s.lower() for s in _text_list(meal.get("inventory"), 20)}
    # 原话中“冰箱里有 X”未进入结构化 intent 时也能作为库存食材参与温和匹配。
    for m in re.finditer(r"(?:冰箱(?:里|内)?|家里|家中)(?:有|还有|剩下)\s*([^，。！？；;]{1,20})", query):
        for part in re.split(r"[、和跟与\s]+", m.group(1)):
            cleaned = re.split(r"[，,]|想|推荐|做", part)[0].strip().lower()
            if 2 <= len(cleaned) <= 6:
                inventory.add({"西红柿": "番茄"}.get(cleaned, cleaned))

    context = {
        "query": query,
        "ingredient_text": _ingredient_text,
        "include_terms": include_terms,
        "keyword_terms": keyword_terms,
        "taste_terms": _text_list(intent.get("tastes"), 6),
        "wants_spicy": intent.get("spice_level") in ("medium", "hot"),
        "occasion": meal.get("occasion") if isinstance(meal.get("occasion"), str) else "",
        "inventory": sorted(inventory),
        "favorites": set(_text_list(meal.get("favorites"), 40)),
        "less_liked": set(_text_list(meal.get("less_liked"), 40)),
        "history_ids": {
            item.get("id") for item in (meal.get("cooking_history") or [])[:12]
            if isinstance(item, dict) and isinstance(item.get("id"), str)
        },
        "recent_ids": set(_text_list(meal.get("recent_suggestions"), 30)),
        "available_minutes": meal.get("available_minutes"),
        "staple_query_terms": [w for w in _STAPLE_QUERY_WORDS if w in query],
    }

    scored = [(_score_row(row, context), row) for row in eligible]
    scored.sort(key=lambda item: (-item[0], item[1]["estimated_minutes"], item[1]["id"]))
    ranked = [row for _, row in scored]

    pool = []
    pool_ids = set()
    primary_counts = {}
    for lid in locked_ids:
        row = eligible_by_id[lid]
        pool.append(row)
        pool_ids.add(row["id"])
        p = row.get("primary_ingredient") or ""
        if p:
            primary_counts[p] = primary_counts.get(p, 0) + 1

    pool_limit = max(POOL_SIZE, len(pool))
    max_per_primary = MAX_PRIMARY_IN_POOL

    def can_add(row):
        if row["id"] in pool_ids or len(pool) >= pool_limit:
            return False
        p = row.get("primary_ingredient") or ""
        return not p or primary_counts.get(p, 0) < max_per_primary

    def add(row):
        pool.append(row)
        pool_ids.add(row["id"])
        p = row.get("primary_ingredient") or ""
        if p:
            primary_counts[p] = primary_counts.get(p, 0) + 1

    # 指定独立主食槽时，先为主食单独预留充足同类型白名单候选（不占主料上限 4 的配额）。
    if staple_type in STAPLE_FOOD_TYPES:
        staple_added = sum(
            1 for row in pool
            if row["id"] not in locked_set and row_table_role(row) == "主食"
        )
        for row in ranked:
            if staple_added >= STAPLE_POOL_QUOTA or len(pool) >= pool_limit:
                break
            if (
                row["id"] not in pool_ids
                and row_table_role(row) == "主食"
                and row_staple_type(row) == staple_type
            ):
                add(row)
                staple_added += 1

    remaining_target = max(0, pool_limit - len(pool))
    for role, weight in ROLE_WEIGHTS:
        quota = max(2, round(remaining_target * weight)) if role != "其他" else max(1, round(remaining_target * weight))
        if staple_type is not None and role == "主食":
            continue
        taken = 0
        for row in ranked:
            if taken >= quota or len(pool) >= pool_limit:
                break
            if row_table_role(row) == role and can_add(row):
                add(row)
                taken += 1
    for row in ranked:
        if len(pool) >= pool_limit:
            break
        if can_add(row):
            add(row)
    if len(pool) < pool_limit:
        for row in ranked:
            if len(pool) >= pool_limit:
                break
            if row["id"] not in pool_ids:
                add(row)

    # 给模型的候选按得分降序排列（锁定菜仍排在最前）。
    score_by_id = {row["id"]: score for score, row in scored}
    ordered = [row for row in pool if row["id"] in locked_ids]
    rest = sorted(
        [row for row in pool if row["id"] not in locked_ids],
        key=lambda r: (-score_by_id.get(r["id"], 0), r["id"]),
    )
    pool_ordered = ordered + rest

    soft = meal.get("budget_mode") == "soft"
    ignore_budget = soft or meal.get("ignore_budget") is True
    budget_cents = None if ignore_budget else meal.get("budget_cents")
    if budget_cents is not None and (type(budget_cents) is not int or budget_cents <= 0):
        raise CatalogError(400, "预算数值有误。")
    model_pool = [_model_candidate(row, budget_cents, people) for row in pool_ordered]

    model_meal = {
        key: meal[key] for key in (
            "occasion", "people", "dish_count", "budget_mode", "serve_at", "request_text",
            "saved_taste", "history_tastes", "excluded", "meatless", "vegan", "resources",
            "inventory", "locked_ids", "goal", "skill", "available_minutes",
        ) if key in meal
    }
    if budget_cents is not None:
        model_meal["budget_cents"] = budget_cents
    if staple_type is not None:
        model_meal["staple_type"] = staple_type
        locked_staples = sum(
            1 for lid in locked_ids if row_table_role(by_id[lid]) == "主食"
        )
        target_staples = (
            (locked_staples if locked_staples > 0 else 1)
            if staple_type in STAPLE_FOOD_TYPES
            else locked_staples
        )
        if dish_count is not None:
            # dish_count 对模型保持“最终返回总道数”的含义，另附非主食道数供校验。
            model_meal["non_staple_dish_count"] = dish_count
            model_meal["dish_count"] = dish_count + target_staples
        # 不向模型传递互相矛盾的内部主食标记（如 intent.skip_staple）。
        model_meal["skip_staple"] = staple_type == "none"
    return model_meal, model_pool, pool_ordered


def target_staple_count(model_pool, meal):
    """按 staple_type 与保留主食计算本餐应有的主食总数（锁定主食满足主食槽）。"""
    st = meal.get("staple_type") if isinstance(meal, dict) else None
    if st not in STAPLE_TYPE_VALUES:
        return None
    locked = set(meal.get("locked_ids") or ())
    by_id = {row["id"]: row for row in model_pool}
    locked_staples = sum(
        1 for lid in locked
        if lid in by_id and row_table_role(by_id[lid]) == "主食"
    )
    if st in STAPLE_FOOD_TYPES:
        return locked_staples if locked_staples > 0 else 1
    return locked_staples


def _repair_staple_plan_selection(result, model_pool, meal):
    """独立主食槽模式的硬修复：保证主食类型、份数、菜/汤数量、保留菜与 family 唯一。"""
    st = meal.get("staple_type")
    if not isinstance(result, dict):
        raise ValueError("invalid result")
    selected = result.get("dish_ids")
    reason = result.get("reason")
    by_id = {row["id"]: row for row in model_pool}
    if (not isinstance(selected, list) or not selected
            or not all(isinstance(did, str) and did in by_id for did in selected)
            or not isinstance(reason, str) or not reason.strip()):
        raise ValueError("invalid model output")

    locked_list = [lid for lid in meal.get("locked_ids") or [] if lid in by_id]
    locked_set = set(locked_list)
    target_staples = target_staple_count(model_pool, meal)

    non_pool = [r for r in model_pool if row_table_role(r) != "主食"]
    locked_non = [by_id[lid] for lid in locked_list if row_table_role(by_id[lid]) != "主食"]
    locked_staples = [by_id[lid] for lid in locked_list if row_table_role(by_id[lid]) == "主食"]

    non_target = meal.get("non_staple_dish_count")
    if type(non_target) is not int:
        if type(meal.get("dish_count")) is int:
            non_target = max(0, meal["dish_count"] - target_staples)
        else:
            model_non = {
                did for did in selected
                if did not in locked_set and row_table_role(by_id[did]) != "主食"
            }
            non_target = max(len(locked_non), min(8, max(1, len(model_non) + len(locked_non))))
    non_target = max(len(locked_non), min(8, non_target))

    used_ids = set()
    used_family = set()
    kept_non = []

    def fits_non(cid, *, allow_clash=False):
        if cid in used_ids or by_id[cid]["family"] in used_family:
            return False
        if allow_clash:
            return True
        cprimary = (by_id[cid].get("main_ingredient") or "").strip()
        if cprimary and cprimary in used_primary:
            return False
        return not (mains_of(cid) & used_mains)

    used_primary = set()
    used_mains = set()

    def mains_of(cid):
        return {m for m in (by_id[cid].get("main_foods") or []) if m}

    def accept_non(cid):
        kept_non.append(cid)
        used_ids.add(cid)
        cprimary = (by_id[cid].get("main_ingredient") or "").strip()
        if cprimary:
            used_primary.add(cprimary)
        used_mains.update(mains_of(cid))
        used_family.add(by_id[cid]["family"])

    for row in locked_non:
        accept_non(row["id"])

    ordered_model_non = []
    for did in selected:
        if did not in locked_set and row_table_role(by_id[did]) != "主食" and did not in ordered_model_non:
            ordered_model_non.append(did)

    for pass_index in range(2):
        for did in ordered_model_non:
            if len(kept_non) >= non_target:
                break
            if fits_non(did, allow_clash=(pass_index == 1)):
                accept_non(did)
    for row in non_pool:
        if len(kept_non) >= non_target:
            break
        for allow_clash in (False, True):
            if fits_non(row["id"], allow_clash=allow_clash):
                accept_non(row["id"])
                break
    if len(kept_non) < non_target:
        raise ValueError("insufficient non-staple candidates after repair")

    chosen_staple_ids = [r["id"] for r in locked_staples]
    for sid in chosen_staple_ids:
        used_ids.add(sid)
        used_family.add(by_id[sid]["family"])

    if st in STAPLE_FOOD_TYPES and target_staples > len(chosen_staple_ids):
        staple_pool = [
            r for r in model_pool
            if row_table_role(r) == "主食"
            and row_staple_type(r) == st
            and r["id"] not in used_ids
            and r["family"] not in used_family
        ]
        model_staple_first = [r for r in staple_pool if r["id"] in selected]
        model_staple_first.sort(key=lambda r: selected.index(r["id"]))
        rest_staples = [r for r in staple_pool if r["id"] not in selected]
        ordered_staples = model_staple_first + rest_staples
        # 优先选与已选菜主料不冲突的主食；找不到再放宽主料重叠但保持 family 唯一。
        non_foods = set(used_primary) | set(used_mains)
        for relax in (False, True):
            picked = None
            for row in ordered_staples:
                if relax:
                    picked = row
                    break
                p = (row.get("main_ingredient") or "").strip()
                foods = {p} if p else set()
                foods.update(m for m in (row.get("main_foods") or []) if m)
                if not (foods & non_foods):
                    picked = row
                    break
            if picked is not None:
                chosen_staple_ids.append(picked["id"])
                used_ids.add(picked["id"])
                used_family.add(picked["family"])
                break
        if len(chosen_staple_ids) < target_staples:
            raise ValueError("no matching staple available after repair")

    final_ids = kept_non[:non_target] + chosen_staple_ids
    return {"dish_ids": final_ids, "reason": reason.strip()[:180]}


def repair_catalog_selection(result, model_pool, meal):
    st = meal.get("staple_type") if isinstance(meal, dict) else None
    # Only relax diversity for an ingredient explicitly requested in the original
    # text. Keep the original pool intact for ID, family and staple validation.
    repeat = result.get("repeat_ingredient") if isinstance(result, dict) else None
    quote = result.get("repeat_quote") if isinstance(result, dict) else None
    request = meal.get("request_text")
    if (isinstance(repeat, str) and repeat and isinstance(quote, str) and quote
            and isinstance(request, str) and quote in request
            and repeat in quote.replace("西红柿", "番茄")):
        model_pool = [
            {**row,
             "main_ingredient": "" if row.get("main_ingredient") == repeat else row.get("main_ingredient"),
             "main_foods": [v for v in row.get("main_foods") or [] if v != repeat]}
            for row in model_pool
        ]
    repair = _repair_staple_plan_selection if st in STAPLE_TYPE_VALUES else _repair_legacy_selection
    cleaned = repair(result, model_pool, meal)
    if sorted(cleaned["dish_ids"]) != sorted(result["dish_ids"]):
        cleaned["reason"] = "已根据本餐的主食、保留菜和搭配要求调整菜单。"
    return cleaned


def _repair_legacy_selection(result, model_pool, meal):
    """Keep model choices where possible; replace duplicate non-locked families/primaries.

    Returns a dict suitable for validate_proposal. Raises ValueError on invalid shape.
    """
    if not isinstance(result, dict):
        raise ValueError("invalid result")
    selected = result.get("dish_ids")
    reason = result.get("reason")
    by_id = {row["id"]: row for row in model_pool}
    if (not isinstance(selected, list) or not selected
            or not all(isinstance(did, str) and did in by_id for did in selected)
            or not isinstance(reason, str) or not reason.strip()):
        raise ValueError("invalid model output")

    locked = set(meal.get("locked_ids") or [])
    target_n = meal.get("dish_count") if type(meal.get("dish_count")) is int else len(selected)
    target_n = max(1, min(8, max(target_n, len(locked))))

    ordered_input = [lid for lid in meal.get("locked_ids") or [] if lid in by_id]
    for did in selected:
        if did not in ordered_input:
            ordered_input.append(did)

    def primary_of(did):
        return (by_id[did].get("main_ingredient") or "").strip()

    kept = []
    used_ids = set()
    used_primary = set()
    used_mains = set()
    used_family = set()

    def mains_of(cid):
        return {m for m in (by_id[cid].get("main_foods") or []) if m}

    def fits(cid, *, allow_primary_clash=False):
        if cid in used_ids or by_id[cid]["family"] in used_family:
            return False
        if allow_primary_clash:
            return True
        cprimary = primary_of(cid)
        if cprimary and cprimary in used_primary:
            return False
        return not (mains_of(cid) & used_mains)

    def accept(cid):
        kept.append(cid)
        used_ids.add(cid)
        cprimary = primary_of(cid)
        if cprimary:
            used_primary.add(cprimary)
        used_mains.update(mains_of(cid))
        used_family.add(by_id[cid]["family"])

    # 先放保留菜，再按模型顺序放置其余菜；前两位主料有交集时从候选池挑同角色替代菜。
    for did in ordered_input:
        if did in locked and did not in used_ids:
            accept(did)

    for did in ordered_input:
        if len(kept) >= target_n:
            break
        if did in used_ids:
            continue
        if not fits(did):
            replacement = None
            role = by_id[did].get("table_role")
            for allow_primary_clash in (False, True):
                for same_role in (True, False):
                    for candidate in model_pool:
                        if same_role and role and candidate.get("table_role") != role:
                            continue
                        if fits(candidate["id"], allow_primary_clash=allow_primary_clash):
                            replacement = candidate["id"]
                            break
                    if replacement is not None:
                        break
                if replacement is not None:
                    break
            if replacement is not None:
                accept(replacement)
            else:
                accept(did)
        else:
            accept(did)

    if len(kept) < target_n:
        for candidate in model_pool:
            if len(kept) >= target_n:
                break
            if fits(candidate["id"], allow_primary_clash=True):
                accept(candidate["id"])

    return {"dish_ids": kept[:target_n], "reason": reason.strip()[:180]}
