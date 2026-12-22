#!/usr/bin/env bash
# Phase 2b: instances. Run after accounts.sh
set -e
P="$HOME/ascend"
K="$P/app/src/main/java/com/ascend/launcher"
A="$K/ui/App.kt"

sed -i '/val state by vm.state/d' "$A"
sed -i 's/Tab\.Play -> Column.*/Tab.Play -> Column { AccountBar(); PlayScreen(vm) { tab = Tab.Instances } }/' "$A"
sed -i 's/Tab\.Instances -> InstancesScreen.*/Tab.Instances -> InstancesScreen(vm) { tab = Tab.Play }/' "$A"

cat > "$K/LauncherViewModel.kt" <<'EOF'
package com.ascend.launcher

import android.app.Application
import androidx.compose.runtime.*
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import java.io.File
import java.io.IOException
import java.net.URL
import java.util.UUID
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject

data class Instance(val id: String, val name: String, val version: String, val loader: String)
data class Version(val id: String, val type: String)

class LauncherViewModel(app: Application) : AndroidViewModel(app) {
    private val root = File(app.filesDir, "instances")
    private val index = File(app.filesDir, "instances.json")
    private val cache = File(app.filesDir, "versions.json")
    private val prefs = app.getSharedPreferences("launcher", 0)

    var instances by mutableStateOf(load())
        private set
    var selected by mutableStateOf(prefs.getString("selected", null))
        private set
    var versions by mutableStateOf(emptyList<Version>())
        private set
    var error by mutableStateOf<String?>(null)
        private set

    val current get() = instances.find { it.id == selected } ?: instances.firstOrNull()

    fun select(id: String) {
        selected = id
        prefs.edit().putString("selected", id).apply()
    }

    fun create(name: String, version: String, loader: String) {
        val id = UUID.randomUUID().toString()
        listOf("mods", "config", "saves", "screenshots", "resourcepacks", "shaderpacks")
            .forEach { File(root, "$id/$it").mkdirs() }
        instances = instances + Instance(id, name, version, loader)
        save()
        select(id)
    }

    fun delete(id: String) {
        File(root, id).deleteRecursively()
        instances = instances.filterNot { it.id == id }
        save()
    }

    fun fetchVersions() {
        viewModelScope.launch {
            error = null
            try {
                versions = withContext(Dispatchers.IO) {
                    val text = try {
                        URL("https://piston-meta.mojang.com/mc/game/version_manifest_v2.json")
                            .readText().also { cache.writeText(it) }
                    } catch (e: IOException) {
                        if (cache.exists()) cache.readText() else throw e
                    }
                    val a = JSONObject(text).getJSONArray("versions")
                    List(a.length()) {
                        val v = a.getJSONObject(it)
                        Version(v.getString("id"), v.getString("type"))
                    }
                }
            } catch (e: Exception) {
                error = "Couldn’t load versions. Check your connection and reopen this box."
            }
        }
    }

    private fun save() {
        index.writeText(JSONArray(instances.map {
            JSONObject().put("id", it.id).put("name", it.name)
                .put("version", it.version).put("loader", it.loader)
        }).toString())
    }

    private fun load(): List<Instance> = runCatching {
        val a = JSONArray(index.readText())
        List(a.length()) {
            val o = a.getJSONObject(it)
            Instance(o.getString("id"), o.getString("name"),
                o.getString("version"), o.getString("loader"))
        }
    }.getOrDefault(emptyList())
}
EOF

cat > "$K/ui/Screens.kt" <<'EOF'
package com.ascend.launcher.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.ascend.launcher.Instance
import com.ascend.launcher.LauncherViewModel

@Composable
fun PlayScreen(vm: LauncherViewModel, onCreate: () -> Unit) {
    val instance = vm.current
    var notice by remember { mutableStateOf(false) }
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(20.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        if (instance == null) {
            Text("No instances yet")
            Button(onClick = onCreate) { Text("Create an instance") }
        } else Card(Modifier.fillMaxWidth()) {
            val low = MaterialTheme.colorScheme.primary
            val top = MaterialTheme.colorScheme.secondary
            Canvas(Modifier.fillMaxWidth().height(140.dp)) {
                val step = size.width / 8
                for (i in 0 until 8) {
                    val h = size.height * (i + 1) / 10
                    drawRect(if (i == 7) top else low.copy(alpha = 0.15f + i * 0.1f),
                        Offset(i * step, size.height - h), Size(step - 4.dp.toPx(), h))
                }
            }
            Column(Modifier.padding(20.dp)) {
                Text(instance.name, style = MaterialTheme.typography.headlineLarge,
                    fontWeight = FontWeight.Black)
                Text("Minecraft ${instance.version}, ${instance.loader}")
                Spacer(Modifier.height(16.dp))
                Button(onClick = { notice = true }, Modifier.fillMaxWidth().height(56.dp)) {
                    Text("Launch", style = MaterialTheme.typography.titleLarge)
                }
            }
        }
        if (notice) Text("Launching isn’t built yet. It comes last.")
    }
}

@Composable
fun InstancesScreen(vm: LauncherViewModel, onPicked: () -> Unit) {
    var creating by remember { mutableStateOf(false) }
    var doomed by remember { mutableStateOf<Instance?>(null) }
    LazyColumn(
        contentPadding = PaddingValues(20.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        item { Button(onClick = { creating = true }) { Text("New instance") } }
        items(vm.instances) { item ->
            OutlinedCard(onClick = { vm.select(item.id); onPicked() },
                modifier = Modifier.fillMaxWidth()) {
                ListItem(
                    headlineContent = { Text(item.name) },
                    supportingContent = { Text("${item.version}, ${item.loader}") },
                    trailingContent = {
                        TextButton(onClick = { doomed = item }) { Text("Delete") }
                    },
                )
            }
        }
    }
    if (creating) NewInstance(vm) { creating = false }
    doomed?.let { item ->
        AlertDialog(
            onDismissRequest = { doomed = null },
            title = { Text("Delete ${item.name}?") },
            text = { Text("Its worlds, mods and settings will be deleted too.") },
            confirmButton = {
                TextButton(onClick = { vm.delete(item.id); doomed = null }) { Text("Delete") }
            },
            dismissButton = { TextButton(onClick = { doomed = null }) { Text("Cancel") } },
        )
    }
}

@Composable
private fun Chips(options: List<String>, picked: String, onPick: (String) -> Unit) {
    Row(Modifier.horizontalScroll(rememberScrollState()),
        horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        options.forEach {
            FilterChip(selected = it == picked, onClick = { onPick(it) }, label = { Text(it) })
        }
    }
}

@Composable
private fun NewInstance(vm: LauncherViewModel, close: () -> Unit) {
    var name by remember { mutableStateOf("") }
    var kind by remember { mutableStateOf("Release") }
    var version by remember { mutableStateOf("") }
    var loader by remember { mutableStateOf("Vanilla") }
    LaunchedEffect(Unit) { vm.fetchVersions() }
    val type = mapOf("Release" to "release", "Snapshot" to "snapshot",
        "Beta" to "old_beta", "Alpha" to "old_alpha")[kind]
    val old = kind == "Beta" || kind == "Alpha"
    AlertDialog(
        onDismissRequest = close,
        title = { Text("New instance") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(name, { name = it }, label = { Text("Name") },
                    singleLine = true)
                Chips(listOf("Release", "Snapshot", "Beta", "Alpha"), kind) {
                    kind = it
                    version = ""
                    loader = "Vanilla"
                }
                vm.error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
                if (vm.versions.isEmpty() && vm.error == null) Text("Loading versions…")
                LazyColumn(Modifier.height(180.dp)) {
                    items(vm.versions.filter { it.type == type }) { v ->
                        Row(Modifier.fillMaxWidth().clickable { version = v.id }) {
                            RadioButton(selected = v.id == version,
                                onClick = { version = v.id })
                            Text(v.id, Modifier.padding(top = 12.dp))
                        }
                    }
                }
                Chips(if (old) listOf("Vanilla")
                    else listOf("Vanilla", "Fabric", "Forge", "NeoForge", "Quilt"),
                    loader) { loader = it }
            }
        },
        confirmButton = {
            TextButton(enabled = version.isNotEmpty(), onClick = {
                vm.create(name.trim().ifEmpty { version }, version, loader)
                close()
            }) { Text("Create") }
        },
        dismissButton = { TextButton(onClick = close) { Text("Cancel") } },
    )
}
EOF

cd "$P"
./gradlew assembleDebug --no-daemon
