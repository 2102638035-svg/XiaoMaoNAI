package io.github.xiaomaonai.app

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.security.MessageDigest
import java.util.Locale
import java.util.concurrent.Executors

/**
 * 本地标签词库（tagdict.db）原生引擎
 *
 * - 数据库路径：<应用私有目录>/databases/tagdict.db
 * - 所有 SQLite 查询、MD5 校验、原子替换均在单线程后台执行，绝不阻塞 UI 线程
 * - 搜索算法严格 1:1 复刻服务端 _tag_search / _tag_search_exact，并支持 cn_alias 表
 */
class TagDictEngine(private val context: Context) {
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    private var db: SQLiteDatabase? = null
    private var hasCnAliasTable: Boolean? = null

    private val cjkRegex = Regex("[\\u3400-\\u9fff]")
    private val splitNonCjkRegex = Regex("[\\s_]+")
    private val cjkFiller = "头子儿的色部们很超小大只些个呢吧啊啦呀"

    private fun dbFile(): File {
        val f = context.getDatabasePath("tagdict.db")
        f.parentFile?.let { if (!it.exists()) it.mkdirs() }
        return f
    }

    @Suppress("DEPRECATION")
    private fun isOnWifi(): Boolean {
        return try {
            val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
                ?: return false
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val net = cm.activeNetwork ?: return false
                val caps = cm.getNetworkCapabilities(net) ?: return false
                caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) ||
                    caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
            } else {
                val info = cm.activeNetworkInfo ?: return false
                info.isConnected && (info.type == ConnectivityManager.TYPE_WIFI ||
                    info.type == ConnectivityManager.TYPE_ETHERNET)
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun freeSpaceBytes(): Long {
        return try {
            val dir = dbFile().parentFile ?: context.filesDir
            StatFs(dir.absolutePath).availableBytes
        } catch (_: Exception) {
            -1L
        }
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getDbPath" -> {
                result.success(dbFile().absolutePath)
            }
            "isWifi" -> {
                result.success(isOnWifi())
            }
            "getFreeSpaceBytes" -> {
                result.success(freeSpaceBytes())
            }
            "isReady" -> {
                executor.execute {
                    val ok = ensureOpen() != null
                    postSuccess(result, ok)
                }
            }
            "search" -> {
                val query = call.argument<String>("query") ?: ""
                val limit = (call.argument<Int>("limit") ?: 12).coerceIn(1, 50)
                executor.execute {
                    try {
                        val list = searchTags(query, limit)
                        postSuccess(result, list)
                    } catch (e: Exception) {
                        postError(result, "SEARCH_ERR", e.message ?: "search failed")
                    }
                }
            }
            "md5File" -> {
                val path = call.argument<String>("path") ?: ""
                executor.execute {
                    try {
                        val md5 = computeMd5(File(path))
                        postSuccess(result, md5)
                    } catch (e: Exception) {
                        postError(result, "MD5_ERR", e.message ?: "md5 failed")
                    }
                }
            }
            "replaceDb" -> {
                val tempPath = call.argument<String>("tempPath") ?: ""
                executor.execute {
                    try {
                        val ok = replaceDbAtomic(File(tempPath))
                        postSuccess(result, ok)
                    } catch (e: Exception) {
                        postError(result, "REPLACE_ERR", e.message ?: "replace failed")
                    }
                }
            }
            "deleteDb" -> {
                executor.execute {
                    try {
                        closeDb()
                        val target = dbFile()
                        if (target.exists()) target.delete()
                        File("${target.absolutePath}-wal").delete()
                        File("${target.absolutePath}-shm").delete()
                        File("${target.absolutePath}-journal").delete()
                        postSuccess(result, true)
                    } catch (e: Exception) {
                        postError(result, "DELETE_ERR", e.message ?: "delete failed")
                    }
                }
            }
            else -> result.notImplemented()
        }
    }

    fun dispose() {
        executor.execute { closeDb() }
        executor.shutdown()
    }

    private fun postSuccess(result: MethodChannel.Result, value: Any?) {
        mainHandler.post { result.success(value) }
    }

    private fun postError(result: MethodChannel.Result, code: String, msg: String) {
        mainHandler.post { result.error(code, msg, null) }
    }

    private fun closeDb() {
        try {
            db?.close()
        } catch (_: Exception) {
        }
        db = null
        hasCnAliasTable = null
    }

    private fun ensureOpen(): SQLiteDatabase? {
        val cur = db
        if (cur != null && cur.isOpen) return cur
        val file = dbFile()
        if (!file.exists() || file.length() < 4096) return null
        return try {
            val opened = SQLiteDatabase.openDatabase(
                file.absolutePath,
                null,
                SQLiteDatabase.OPEN_READONLY or SQLiteDatabase.NO_LOCALIZED_COLLATORS
            )
            // 校验 tags 表确实存在
            opened.rawQuery(
                "SELECT name FROM sqlite_master WHERE type='table' AND name='tags' LIMIT 1",
                null
            ).use { c ->
                if (!c.moveToFirst()) {
                    opened.close()
                    return null
                }
            }
            hasCnAliasTable = opened.rawQuery(
                "SELECT name FROM sqlite_master WHERE type='table' AND name='cn_alias' LIMIT 1",
                null
            ).use { c -> c.moveToFirst() }
            db = opened
            opened
        } catch (_: Exception) {
            closeDb()
            null
        }
    }

    private fun replaceDbAtomic(tempFile: File): Boolean {
        if (!tempFile.exists() || tempFile.length() < 4096) return false
        // 1. 先验证临时库完整可读且包含 tags 表
        var testDb: SQLiteDatabase? = null
        try {
            testDb = SQLiteDatabase.openDatabase(
                tempFile.absolutePath,
                null,
                SQLiteDatabase.OPEN_READONLY or SQLiteDatabase.NO_LOCALIZED_COLLATORS
            )
            val valid = testDb.rawQuery(
                "SELECT name FROM sqlite_master WHERE type='table' AND name='tags' LIMIT 1",
                null
            ).use { it.moveToFirst() }
            if (!valid) return false
        } catch (_: Exception) {
            return false
        } finally {
            try {
                testDb?.close()
            } catch (_: Exception) {
            }
        }

        // 2. 关闭旧连接并原子替换
        closeDb()
        val target = dbFile()
        val backup = File("${target.absolutePath}.old")
        if (backup.exists()) backup.delete()
        val hadOld = target.exists()
        if (hadOld && !target.renameTo(backup)) {
            target.delete()
        }
        File("${target.absolutePath}-wal").delete()
        File("${target.absolutePath}-shm").delete()
        File("${target.absolutePath}-journal").delete()

        val moved = tempFile.renameTo(target)
        if (!moved) {
            // 跨目录时兜底拷贝
            try {
                tempFile.copyTo(target, overwrite = true)
                tempFile.delete()
            } catch (_: Exception) {
                if (backup.exists()) backup.renameTo(target)
                return false
            }
        }
        if (backup.exists()) backup.delete()
        return ensureOpen() != null
    }

    private fun computeMd5(file: File): String {
        val md = MessageDigest.getInstance("MD5")
        val buf = ByteArray(256 * 1024)
        FileInputStream(file).use { fis ->
            while (true) {
                val n = fis.read(buf)
                if (n <= 0) break
                md.update(buf, 0, n)
            }
        }
        val digest = md.digest()
        val sb = StringBuilder(digest.size * 2)
        for (b in digest) {
            sb.append(String.format(Locale.ROOT, "%02x", b))
        }
        return sb.toString()
    }

    private data class TagRow(
        val tag: String,
        val tagSp: String,
        val cn: String,
        val wiki: String,
        val cnt: Long,
        val aliasesSp: String,
        val matchedAliases: MutableList<String> = mutableListOf()
    )

    private data class ScoredTag(
        val score: Int,
        val cnt: Long,
        val tag: String,
        val cn: String,
        val desc: String
    )

    private fun searchTags(query: String, limit: Int): List<Map<String, Any>> {
        val raw = query.trim()
        if (raw.isEmpty() || raw.length > 60) return emptyList()
        val database = ensureOpen() ?: throw IllegalStateException("tagdict.db not ready")

        val exact = searchExact(database, raw, limit)
        if (exact.isNotEmpty()) return exact

        // 模糊兜底（严格按任务书第六步）
        if (cjkRegex.containsMatchIn(raw)) {
            for (variant in cjkVariants(raw)) {
                val got = searchExact(database, variant, limit)
                if (got.isNotEmpty()) return got
            }
        } else {
            val pieces = raw.lowercase(Locale.ROOT)
                .split(splitNonCjkRegex)
                .filter { it.length >= 3 }
            for (piece in pieces) {
                val got = searchExact(database, piece, limit)
                if (got.isNotEmpty()) return got
            }
        }
        return emptyList()
    }

    private fun cjkVariants(raw: String): List<String> {
        val out = ArrayList<String>()
        val sb = StringBuilder()
        for (ch in raw) {
            if (ch !in cjkFiller) sb.append(ch)
        }
        val stripped = sb.toString()
        if (stripped.isNotEmpty() && stripped != raw && stripped.length >= 2) {
            out.add(stripped)
        }
        if (raw.length >= 3) {
            for (i in 0 until raw.length - 1) {
                val w = raw.substring(i, i + 2)
                if (w !in out) out.add(w)
            }
        }
        return out
    }

    private fun searchExact(
        database: SQLiteDatabase,
        raw: String,
        limit: Int
    ): List<Map<String, Any>> {
        val isCjk = cjkRegex.containsMatchIn(raw)
        val norm = raw.lowercase(Locale.ROOT).replace('_', ' ')

        val rowMap = LinkedHashMap<String, TagRow>()

        if (isCjk) {
            val likeArg = "%$raw%"
            database.rawQuery(
                "SELECT tag, tag_sp, cn, wiki, cnt, aliases_sp FROM tags WHERE cn LIKE ? LIMIT 4000",
                arrayOf(likeArg)
            ).use { c ->
                while (c.moveToNext()) {
                    val tag = c.getString(0) ?: continue
                    rowMap[tag] = TagRow(
                        tag = tag,
                        tagSp = c.getString(1) ?: "",
                        cn = c.getString(2) ?: "",
                        wiki = c.getString(3) ?: "",
                        cnt = if (c.isNull(4)) 0L else c.getLong(4),
                        aliasesSp = c.getString(5) ?: ""
                    )
                }
            }

            // 补充查询 cn_alias 表（如「乌啾」 -> ukusik_(arknights)）
            if (hasCnAliasTable == true) {
                val aliasByTag = LinkedHashMap<String, MutableList<String>>()
                try {
                    database.rawQuery(
                        "SELECT tag, alias FROM cn_alias WHERE alias LIKE ? LIMIT 500",
                        arrayOf(likeArg)
                    ).use { c ->
                        while (c.moveToNext()) {
                            val tag = c.getString(0) ?: continue
                            val al = c.getString(1) ?: continue
                            aliasByTag.getOrPut(tag) { mutableListOf() }.add(al)
                        }
                    }
                } catch (_: Exception) {
                }

                // 已有行直接附加命中的 alias，缺失的行再去 tags 表按 IN (...) 分批查详情
                val missing = ArrayList<String>()
                for ((tag, aliases) in aliasByTag) {
                    val existing = rowMap[tag]
                    if (existing != null) {
                        existing.matchedAliases.addAll(aliases)
                    } else {
                        missing.add(tag)
                    }
                }
                if (missing.isNotEmpty()) {
                    var offset = 0
                    val chunkSize = 400
                    while (offset < missing.size) {
                        val end = minOf(offset + chunkSize, missing.size)
                        val chunk = missing.subList(offset, end)
                        val placeholders = chunk.joinToString(",") { "?" }
                        database.rawQuery(
                            "SELECT tag, tag_sp, cn, wiki, cnt, aliases_sp FROM tags WHERE tag IN ($placeholders)",
                            chunk.toTypedArray()
                        ).use { c ->
                            while (c.moveToNext()) {
                                val tag = c.getString(0) ?: continue
                                val r = TagRow(
                                    tag = tag,
                                    tagSp = c.getString(1) ?: "",
                                    cn = c.getString(2) ?: "",
                                    wiki = c.getString(3) ?: "",
                                    cnt = if (c.isNull(4)) 0L else c.getLong(4),
                                    aliasesSp = c.getString(5) ?: ""
                                )
                                aliasByTag[tag]?.let { r.matchedAliases.addAll(it) }
                                rowMap[tag] = r
                            }
                        }
                        offset = end
                    }
                }
            }
        } else {
            val prefixArg = "$norm%"
            val likeArg = "%$norm%"
            database.rawQuery(
                "SELECT tag, tag_sp, cn, wiki, cnt, aliases_sp FROM tags " +
                    "WHERE tag_sp LIKE ? OR tag_sp LIKE ? OR aliases_sp LIKE ? LIMIT 4000",
                arrayOf(prefixArg, likeArg, likeArg)
            ).use { c ->
                while (c.moveToNext()) {
                    val tag = c.getString(0) ?: continue
                    rowMap[tag] = TagRow(
                        tag = tag,
                        tagSp = c.getString(1) ?: "",
                        cn = c.getString(2) ?: "",
                        wiki = c.getString(3) ?: "",
                        cnt = if (c.isNull(4)) 0L else c.getLong(4),
                        aliasesSp = c.getString(5) ?: ""
                    )
                }
            }
        }

        val scored = ArrayList<ScoredTag>(rowMap.size)
        for (row in rowMap.values) {
            if (row.cnt <= 0L) continue
            var score = 0
            if (isCjk) {
                if (row.cn.isNotEmpty()) {
                    for (part in row.cn.split(',')) {
                        val c = part.trim()
                        if (c.isEmpty()) continue
                        if (c == raw) {
                            score = 3
                            break
                        } else if (c.startsWith(raw)) {
                            if (score < 2) score = 2
                        } else if (c.contains(raw)) {
                            if (score < 1) score = 1
                        }
                    }
                }
                if (score < 3 && row.matchedAliases.isNotEmpty()) {
                    for (al in row.matchedAliases) {
                        val c = al.trim()
                        if (c.isEmpty()) continue
                        if (c == raw) {
                            score = 3
                            break
                        } else if (c.startsWith(raw)) {
                            if (score < 2) score = 2
                        } else if (c.contains(raw)) {
                            if (score < 1) score = 1
                        }
                    }
                }
            } else {
                val nm = row.tagSp.lowercase(Locale.ROOT)
                score = when {
                    nm == norm -> 3
                    nm.startsWith(norm) -> 2
                    nm.contains(norm) -> 1
                    else -> {
                        var s = 0
                        if (row.aliasesSp.isNotEmpty()) {
                            for (part in row.aliasesSp.split(',')) {
                                val a = part.trim().lowercase(Locale.ROOT)
                                if (a.isEmpty()) continue
                                if (a == norm) {
                                    s = 3
                                    break
                                } else if (a.startsWith(norm)) {
                                    if (s < 2) s = 2
                                } else if (a.contains(norm)) {
                                    if (s < 1) s = 1
                                }
                            }
                        }
                        s
                    }
                }
            }

            if (score > 0) {
                val displayCn = if (row.cn.isNotEmpty()) {
                    row.cn
                } else {
                    row.matchedAliases.firstOrNull() ?: ""
                }
                scored.add(ScoredTag(score, row.cnt, row.tag, displayCn, row.wiki))
            }
        }

        scored.sortWith(
            compareByDescending<ScoredTag> { it.score }
                .thenByDescending { it.cnt }
        )

        val takeCount = minOf(limit, scored.size)
        val out = ArrayList<Map<String, Any>>(takeCount)
        for (i in 0 until takeCount) {
            val s = scored[i]
            out.add(
                mapOf(
                    "tag" to s.tag,
                    "cn" to s.cn,
                    "desc" to s.desc,
                    "count" to s.cnt,
                    "score" to s.score
                )
            )
        }
        return out
    }
}
