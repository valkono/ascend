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

cat > "$K/ui/Discover.kt" <<'EOF'
package com.ascend.launcher.ui

import android.app.Application
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import com.ascend.launcher.Instance
import com.ascend.launcher.LauncherViewModel
import com.ascend.launcher.mods.*
import java.io.File
import java.net.URL
import java.security.MessageDigest
import kotlinx.coroutines.*

class ModsViewModel(app: Application) : AndroidViewModel(app) {
    private val prefs = app.getSharedPreferences("mods", 0)
    var source by mutableStateOf("Modrinth")
    var key by mutableStateOf(prefs.getString("cfKey", "").orEmpty())
    var results by mutableStateOf(emptyList<Mod>())
    var installed by mutableStateOf(emptyList<String>())
    var message by mutableStateOf("")
    var busy by mutableStateOf(false)
    private var searching: Job? = null

    private fun folder(i: Instance) =
        File(getApplication<Application>().filesDir, "instances/${i.id}/mods")

    private fun api(): ModSource {
        if (source == "Modrinth") return Modrinth()
        require(key.isNotBlank()) { "Paste your CurseForge API key" }
        prefs.edit().putString("cfKey", key.trim()).apply()
        return CurseForge(key.trim())
    }

    fun refresh(i: Instance) {
        installed = folder(i).list().orEmpty().filter { it.endsWith(".jar") }.sorted()
    }

    fun remove(i: Instance, name: String) {
        File(folder(i), name).delete()
        refresh(i)
    }

    fun search(i: Instance, query: String) {
        searching?.cancel()
        results = emptyList()
        message = "Searching…"
        searching = viewModelScope.launch {
            try {
                val s = api()
                results = withContext(Dispatchers.IO) { s.search(query, i.version, i.loader) }
                message = if (results.isEmpty()) "No mods found" else ""
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                message = e.message ?: "Search failed"
            }
        }
    }

    fun install(i: Instance, mod: Mod) {
        busy = true
        message = "Installing ${mod.title}…"
        viewModelScope.launch {
            try {
                val s = api()
                val count = withContext(Dispatchers.IO) {
                    val queue = ArrayDeque(listOf(Dep(mod.id)))
                    val seen = mutableSetOf<String>()
                    val files = mutableListOf<ModFile>()
                    while (queue.isNotEmpty()) {
                        val d = queue.removeFirst()
                        if (!seen.add(d.project.ifEmpty { d.version })) continue
                        val f = s.file(d, i.version, i.loader)
                        files += f
                        queue.addAll(f.deps)
                    }
                    files.forEach { download(folder(i), it) }
                    files.size
                }
                message = "Installed ${mod.title} ($count files)"
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                message = e.message ?: "Install failed"
            }
            refresh(i)
            busy = false
        }
    }

    private fun download(dir: File, f: ModFile) {
        dir.mkdirs()
        val target = File(dir, File(f.name).name)
        val part = File(dir, target.name + ".part")
        val digest = MessageDigest.getInstance("SHA-1")
        URL(f.url).openStream().use { input ->
            part.outputStream().use { out ->
                val buffer = ByteArray(65536)
                while (true) {
                    val n = input.read(buffer)
                    if (n < 0) break
                    digest.update(buffer, 0, n)
                    out.write(buffer, 0, n)
                }
            }
        }
        val hash = digest.digest().joinToString("") { "%02x".format(it) }
        if (f.sha1.isNotEmpty() && !hash.equals(f.sha1, true)) {
            part.delete()
            error("Download was corrupted. Try again.")
        }
        check(part.renameTo(target)) { "Couldn’t save ${target.name}" }
    }
}

@Composable
fun DiscoverScreen(
    vm: ModsViewModel = viewModel(),
    launcher: LauncherViewModel = viewModel(),
) {
    val instance = launcher.current
    var query by remember { mutableStateOf("") }
    if (instance == null || instance.loader == "Vanilla") {
        Text("Select a Fabric, Forge, NeoForge or Quilt instance first.",
            Modifier.padding(24.dp))
        return
    }
    LaunchedEffect(instance.id, vm.source) {
        vm.refresh(instance)
        vm.search(instance, query)
    }
    LazyColumn(
        contentPadding = PaddingValues(20.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        item {
            Text("${instance.name}: ${instance.version}, ${instance.loader}")
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                listOf("Modrinth", "CurseForge").forEach {
                    FilterChip(selected = vm.source == it, enabled = !vm.busy,
                        onClick = { vm.source = it }, label = { Text(it) })
                }
            }
            if (vm.source == "CurseForge") OutlinedTextField(vm.key, { vm.key = it },
                label = { Text("API key") }, singleLine = true,
                visualTransformation = PasswordVisualTransformation())
            OutlinedTextField(query, { query = it },
                label = { Text("Search mods") }, singleLine = true)
            Button(onClick = { vm.search(instance, query) }) { Text("Search") }
            Text(vm.message)
        }
        if (vm.installed.isNotEmpty()) item { Text("Installed") }
        items(vm.installed) { name ->
            ListItem(headlineContent = { Text(name) }, trailingContent = {
                TextButton(onClick = { vm.remove(instance, name) }) { Text("Remove") }
            })
        }
        items(vm.results) { mod ->
            OutlinedCard(Modifier.fillMaxWidth()) {
                ListItem(
                    headlineContent = { Text(mod.title) },
                    supportingContent = { Text(mod.summary, maxLines = 2) },
                    trailingContent = {
                        TextButton(enabled = !vm.busy,
                            onClick = { vm.install(instance, mod) }) { Text("Install") }
                    },
                )
            }
        }
    }
}
EOF

cd "$P"
./gradlew assembleDebug --no-daemon
