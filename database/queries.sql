-- 查询实际的工作台保存记录。返回保存版本和业务记录数量。
SELECT
    revision AS saved_versions,
    updated_at,
    COALESCE(json_array_length(snapshot, '$.history'), 0) AS completed_meals,
    COALESCE(json_array_length(snapshot, '$.favorites'), 0) AS favorites,
    COALESCE(json_array_length(snapshot, '$.posts'), 0) AS posts,
    json_extract(snapshot, '$.current.phase') AS current_phase
FROM workspaces
ORDER BY updated_at DESC, revision DESC;
