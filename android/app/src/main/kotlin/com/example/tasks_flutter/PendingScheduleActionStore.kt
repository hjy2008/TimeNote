package com.example.tasks_flutter

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

/**
 * 通知按钮（用户标签 + 删除）写入的「待应用动作」队列。
 *
 * 点击通知按钮时 App 可能根本没在运行（进程可能被杀），这时没法直接改
 * Flutter 侧的 SQLite；于是先把动作落到 SharedPreferences：
 * - 改标签：{type:"priority", id, tag_id, priority}
 *   （tag_id 是用户标签 id；priority 是旧版数值，保留给旧版 Dart 兼容）
 * - 删除日程：{type:"delete", id}
 * 再由 Dart 启动时 `consumePendingScheduleActions` 取走并应用后清空。
 *
 * 规则：
 * - 同一日程的改标签只保留最后一次点选；
 * - 删除是终态动作：入队时清掉该日程所有旧动作，避免「先删了又被补一条改标签」。
 *
 * 沿用 2.12 及更早版本的 SharedPreferences 文件名 [PREF]，升级后旧队列也能被消费
 * （旧格式没有 `type` 字段，按「改标签」处理）。
 */
object PendingScheduleActionStore {
    private const val PREF = "tasks_pending_priority"
    private const val KEY = "actions"

    const val TYPE_PRIORITY = "priority"
    const val TYPE_DELETE = "delete"

    @Synchronized
    fun enqueueTag(context: Context, id: String, tagId: String?, priority: Int) {
        val arr = readQueue(context)
        removeFor(arr, id)
        val entry = JSONObject()
            .put("type", TYPE_PRIORITY)
            .put("id", id)
            .put("priority", priority)
        if (!tagId.isNullOrBlank()) entry.put("tag_id", tagId)
        arr.put(entry)
        writeQueue(context, arr)
    }

    @Synchronized
    fun enqueueDelete(context: Context, id: String) {
        val arr = readQueue(context)
        removeFor(arr, id)
        arr.put(JSONObject().put("type", TYPE_DELETE).put("id", id))
        writeQueue(context, arr)
    }

    /** 返回 [{type, id, priority?, tag_id?}] 并清空队列（Dart 侧负责应用） */
    @Synchronized
    fun consume(context: Context): List<Map<String, Any>> {
        val prefs = context.applicationContext
            .getSharedPreferences(PREF, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY, "[]") ?: "[]"
        prefs.edit().remove(KEY).commit()
        val arr = parse(raw)
        val out = ArrayList<Map<String, Any>>()
        for (i in 0 until arr.length()) {
            val o = arr.optJSONObject(i) ?: continue
            val id = o.optString("id")
            if (id.isEmpty()) continue
            // 旧格式（2.12 及更早）没有 type，按改优先级处理
            val type = o.optString("type").ifEmpty { TYPE_PRIORITY }
            val entry = HashMap<String, Any>()
            entry["type"] = type
            entry["id"] = id
            if (type == TYPE_PRIORITY) {
                entry["priority"] = o.optInt("priority", 0)
                val tagId = o.optString("tag_id")
                if (tagId.isNotEmpty()) entry["tag_id"] = tagId
            }
            out.add(entry)
        }
        return out
    }

    private fun removeFor(arr: JSONArray, id: String) {
        for (i in arr.length() - 1 downTo 0) {
            val o = arr.optJSONObject(i)
            if (o != null && o.optString("id") == id) arr.remove(i)
        }
    }

    private fun readQueue(context: Context): JSONArray = parse(
        context.applicationContext
            .getSharedPreferences(PREF, Context.MODE_PRIVATE)
            .getString(KEY, "[]")
    )

    private fun writeQueue(context: Context, arr: JSONArray) {
        context.applicationContext
            .getSharedPreferences(PREF, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY, arr.toString())
            .apply()
    }

    private fun parse(json: String?): JSONArray = try {
        JSONArray(json ?: "[]")
    } catch (_: Exception) {
        JSONArray()
    }
}
