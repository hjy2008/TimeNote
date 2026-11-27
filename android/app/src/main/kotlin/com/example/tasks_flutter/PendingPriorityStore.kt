package com.example.tasks_flutter

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

/**
 * 通知按钮（紧急 / 中等 / 一般）写入的「待应用优先级」队列。
 *
 * 点击通知按钮时 App 可能根本没在运行（进程可能被杀），这时没法直接改
 * Flutter 侧的 SQLite；于是先把 {日程 id → 优先级} 落到 SharedPreferences，
 * 再由 Dart 启动时 `consumePendingPriorityActions` 取走并 apply 后清空。
 * 同一日程多次点选只保留最后一次。
 */
object PendingPriorityStore {
    private const val PREF = "tasks_pending_priority"
    private const val KEY = "actions"

    @Synchronized
    fun enqueue(context: Context, id: String, priority: Int) {
        val prefs = context.applicationContext
            .getSharedPreferences(PREF, Context.MODE_PRIVATE)
        val arr = read(prefs.getString(KEY, "[]"))
        // 同一日程只保留最后一次点选
        for (i in arr.length() - 1 downTo 0) {
            val o = arr.optJSONObject(i)
            if (o != null && o.optString("id") == id) arr.remove(i)
        }
        val obj = JSONObject()
        obj.put("id", id)
        obj.put("priority", priority)
        arr.put(obj)
        prefs.edit().putString(KEY, arr.toString()).apply()
    }

    /** 返回 [{id, priority}] 并清空队列（Dart 侧负责应用） */
    @Synchronized
    fun consume(context: Context): List<Map<String, Any>> {
        val prefs = context.applicationContext
            .getSharedPreferences(PREF, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY, "[]") ?: "[]"
        prefs.edit().remove(KEY).commit()
        val arr = read(raw)
        val out = ArrayList<Map<String, Any>>()
        for (i in 0 until arr.length()) {
            val o = arr.optJSONObject(i) ?: continue
            val id = o.optString("id")
            if (id.isEmpty()) continue
            out.add(mapOf("id" to id, "priority" to o.optInt("priority", 0)))
        }
        return out
    }

    private fun read(json: String?): JSONArray = try {
        JSONArray(json ?: "[]")
    } catch (_: Exception) {
        JSONArray()
    }
}
