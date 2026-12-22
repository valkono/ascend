#!/usr/bin/env bash
# Phase 3: mods. Run after instances.sh
set -e
P="$HOME/ascend"
K="$P/app/src/main/java/com/ascend/launcher"
mkdir -p "$K/mods"
sed -i 's/Tab\.Discover -> Soon.*/Tab.Discover -> DiscoverScreen()/' "$K/ui/App.kt"

cat > "$K/mods/Sources.kt" <<'EOF'
package com.ascend.launcher.mods

import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import org.json.JSONArray
import org.json.JSONObject

data class Mod(val id: String, val title: String, val summary: String)
data class Dep(val project: String, val version: String = "")
data class ModFile(val name: String, val url: String, val sha1: String, val deps: List<Dep>)

interface ModSource {
    fun search(query: String, mc: String, loader: String): List<Mod>
    fun file(dep: Dep, mc: String, loader: String): ModFile
}

private fun enc(s: String) = URLEncoder.encode(s, "UTF-8")
private fun JSONObject.str(key: String) = if (isNull(key)) "" else optString(key)
private fun <T> JSONArray.map(f: (JSONObject) -> T) = List(length()) { f(getJSONObject(it)) }

private fun get(url: String, key: String? = null): String {
    val c = URL(url).openConnection() as HttpURLConnection
    c.connectTimeout = 15000
    c.readTimeout = 15000
    c.setRequestProperty("User-Agent", "valkono/ascend")
    if (key != null) c.setRequestProperty("x-api-key", key)
    val code = c.responseCode
    if (code == 401 || code == 403) throw IOException("API key rejected")
    if (code != 200) throw IOException("Server error $code")
    return c.inputStream.bufferedReader().use { it.readText() }
}

class Modrinth : ModSource {
    private val base = "https://api.modrinth.com/v2"

    override fun search(query: String, mc: String, loader: String): List<Mod> {
        val l = loader.lowercase()
        val facets = """[["project_type:mod"],["versions:$mc"],["categories:$l"]]"""
        val r = get("$base/search?limit=20&query=${enc(query)}&facets=${enc(facets)}")
        return JSONObject(r).getJSONArray("hits").map {
            Mod(it.getString("project_id"), it.getString("title"), it.str("description"))
        }
    }

    override fun file(dep: Dep, mc: String, loader: String): ModFile {
        val v = if (dep.version.isNotEmpty()) {
            JSONObject(get("$base/version/${dep.version}"))
        } else {
            val l = enc("""["${loader.lowercase()}"]""")
            val g = enc("""["$mc"]""")
            val all = JSONArray(get("$base/project/${dep.project}/version?loaders=$l&game_versions=$g"))
            if (all.length() == 0) throw IOException("A required mod has no file for this version")
            all.getJSONObject(0)
        }
        val files = v.getJSONArray("files").map { it }
        val f = files.firstOrNull { it.optBoolean("primary") } ?: files.first()
        val deps = v.getJSONArray("dependencies").map { it }
            .filter { it.str("dependency_type") == "required" }
            .map { Dep(it.str("project_id"), it.str("version_id")) }
        return ModFile(f.getString("filename"), f.getString("url"),
            f.getJSONObject("hashes").getString("sha1"), deps)
    }
}

class CurseForge(private val key: String) : ModSource {
    private val base = "https://api.curseforge.com/v1/mods"
    private fun type(loader: String) =
        mapOf("Forge" to 1, "Fabric" to 4, "Quilt" to 5, "NeoForge" to 6).getValue(loader)

    override fun search(query: String, mc: String, loader: String): List<Mod> {
        val r = get("$base/search?gameId=432&classId=6&sortField=2&sortOrder=desc&pageSize=20" +
            "&searchFilter=${enc(query)}&gameVersion=$mc&modLoaderType=${type(loader)}", key)
        return JSONObject(r).getJSONArray("data").map {
            Mod(it.getInt("id").toString(), it.getString("name"), it.str("summary"))
        }
    }

    override fun file(dep: Dep, mc: String, loader: String): ModFile {
        val r = get("$base/${dep.project}/files?pageSize=1&gameVersion=$mc" +
            "&modLoaderType=${type(loader)}", key)
        val data = JSONObject(r).getJSONArray("data")
        if (data.length() == 0) throw IOException("A required mod has no file for this version")
        val f = data.getJSONObject(0)
        val url = f.str("downloadUrl")
        if (url.isEmpty()) throw IOException("The author blocks third-party downloads")
        val sha1 = f.getJSONArray("hashes").map { it }
            .firstOrNull { it.getInt("algo") == 1 }?.getString("value").orEmpty()
        val deps = f.getJSONArray("dependencies").map { it }
            .filter { it.getInt("relationType") == 3 }
            .map { Dep(it.getInt("modId").toString()) }
        return ModFile(f.getString("fileName"), url, sha1, deps)
    }
}
EOF

cat > "$K/ui/Discover.kt" <
