#!/data/data/com.termux/files/usr/bin/bash
# Ascend Launcher, Phase 1: creates ~/ascend and builds a debug APK
set -e
export ANDROID_HOME="$HOME/android-sdk"
[ -d "$ANDROID_HOME/platforms/android-35" ] || { echo "Missing android-35 in $ANDROID_HOME"; exit 1; }
command -v gradle >/dev/null || pkg install -y gradle

P="$HOME/ascend"
S="$P/app/src/main"
K="$S/java/com/ascend/launcher"
mkdir -p "$K/ui" "$S/res/drawable" "$S/res/mipmap-anydpi-v26" "$S/res/values"
cd "$P"

# Make the wrapper before the build files exist, so newer Gradle never reads them
if [ ! -f gradlew ]; then
  : > settings.gradle.kts
  gradle wrapper --gradle-version 8.13
fi

cat > settings.gradle.kts <<'EOF'
pluginManagement { repositories { google(); mavenCentral(); gradlePluginPortal() } }
dependencyResolutionManagement { repositories { google(); mavenCentral() } }
rootProject.name = "Ascend"
include(":app")
EOF

cat > build.gradle.kts <<'EOF'
plugins {
    id("com.android.application") version "8.13.0" apply false
    id("org.jetbrains.kotlin.android") version "2.2.20" apply false
    id("org.jetbrains.kotlin.plugin.compose") version "2.2.20" apply false
}
EOF

cat > gradle.properties <<'EOF'
org.gradle.jvmargs=-Xmx1536m -XX:MaxMetaspaceSize=512m
org.gradle.workers.max=2
kotlin.compiler.execution.strategy=in-process
android.useAndroidX=true
EOF

echo "sdk.dir=$ANDROID_HOME" > local.properties

cat > app/build.gradle.kts <<'EOF'
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}
android {
    namespace = "com.ascend.launcher"
    compileSdk = 35
    defaultConfig {
        applicationId = "com.ascend.launcher"
        minSdk = 26
        targetSdk = 35
        versionCode = 1
        versionName = "0.1"
    }
    buildFeatures { compose = true }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}
kotlin { compilerOptions { jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17) } }
dependencies {
    implementation(platform("androidx.compose:compose-bom:2025.06.01"))
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-core")
    implementation("androidx.activity:activity-compose:1.10.1")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.9.0")
}
EOF

cat > "$S/AndroidManifest.xml" <<'EOF'
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <application android:label="Ascend" android:icon="@mipmap/ic_launcher"
        android:theme="@style/Theme.Ascend">
        <activity android:name=".MainActivity" android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity>
    </application>
</manifest>
EOF

cat > "$S/res/values/styles.xml" <<'EOF'
<resources>
    <color name="night">#10131C</color>
    <style name="Theme.Ascend" parent="android:Theme.Material.NoActionBar">
        <item name="android:windowBackground">@color/night</item>
    </style>
</resources>
EOF

cat > "$S/res/drawable/ic_steps.xml" <<'EOF'
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp" android:height="108dp"
    android:viewportWidth="108" android:viewportHeight="108">
    <path android:fillColor="#7FD8BE"
        android:pathData="M30,62h14v16h-14z M47,48h14v30h-14z M64,32h14v46h-14z" />
</vector>
EOF

cat > "$S/res/mipmap-anydpi-v26/ic_launcher.xml" <<'EOF'
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/night" />
    <foreground android:drawable="@drawable/ic_steps" />
</adaptive-icon>
EOF

cat > "$K/MainActivity.kt" <<'EOF'
package com.ascend.launcher

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import com.ascend.launcher.ui.AscendApp
import com.ascend.launcher.ui.AscendTheme

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        val bars = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT)
        enableEdgeToEdge(statusBarStyle = bars, navigationBarStyle = bars)
        super.onCreate(savedInstanceState)
        setContent { AscendTheme { AscendApp() } }
    }
}
EOF

cat > "$K/LauncherViewModel.kt" <<'EOF'
package com.ascend.launcher

import androidx.lifecycle.ViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update

data class Instance(val name: String, val version: String, val loader: String)

// Sample data until Phase 2 adds real accounts and instances
data class LauncherState(
    val accounts: List<String> = listOf("Steve", "Alex"),
    val account: Int = 0,
    val instances: List<Instance> = listOf(
        Instance("Survival", "1.21.11", "Fabric"),
        Instance("Modded", "1.20.1", "Forge"),
        Instance("Nostalgia", "b1.7.3", "Vanilla"),
    ),
    val selected: Int = 0,
)

class LauncherViewModel : ViewModel() {
    private val _state = MutableStateFlow(LauncherState())
    val state = _state.asStateFlow()
    fun selectAccount(i: Int) = _state.update { it.copy(account = i) }
    fun selectInstance(i: Int) = _state.update { it.copy(selected = i) }
}
EOF

cat > "$K/ui/Theme.kt" <<'EOF'
package com.ascend.launcher.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

private val colors = darkColorScheme(
    primary = Color(0xFF7FD8BE),
    onPrimary = Color(0xFF06231B),
    secondary = Color(0xFFF2C14E),
    secondaryContainer = Color(0xFF26443F),
    background = Color(0xFF10131C),
    surface = Color(0xFF10131C),
    surfaceContainer = Color(0xFF171B28),
    surfaceContainerHighest = Color(0xFF222839),
)

@Composable
fun AscendTheme(content: @Composable () -> Unit) =
    MaterialTheme(colorScheme = colors, content = content)
EOF

cat > "$K/ui/App.kt" <<'EOF'
package com.ascend.launcher.ui

import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.List
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewmodel.compose.viewModel
import com.ascend.launcher.LauncherViewModel

private enum class Tab(val label: String) {
    Play("Play"), Instances("Instances"), Discover("Discover"),
    Controls("Controls"), Settings("Settings")
}

@Composable
fun AscendApp(vm: LauncherViewModel = viewModel()) {
    val state by vm.state.collectAsState()
    var tab by rememberSaveable { mutableStateOf(Tab.Play) }
    Scaffold(bottomBar = {
        NavigationBar {
            Tab.entries.forEach { t ->
                val icon = when (t) {
                    Tab.Play -> Icons.Filled.PlayArrow
                    Tab.Instances -> Icons.AutoMirrored.Filled.List
                    Tab.Discover -> Icons.Filled.Search
                    Tab.Controls -> Icons.Filled.Build
                    Tab.Settings -> Icons.Filled.Settings
                }
                NavigationBarItem(
                    selected = tab == t,
                    onClick = { tab = t },
                    icon = { Icon(icon, contentDescription = null) },
                    label = { Text(t.label, maxLines = 1) },
                )
            }
        }
    }) { padding ->
        Box(Modifier.padding(padding).fillMaxSize()) {
            when (tab) {
                Tab.Play -> PlayScreen(state, vm::selectAccount)
                Tab.Instances -> InstancesScreen(state) { vm.selectInstance(it); tab = Tab.Play }
                Tab.Discover -> Soon("Mod search arrives in Phase 3")
                Tab.Controls -> Soon("Control layouts arrive in Phase 4")
                Tab.Settings -> Soon("Java and renderer settings arrive in Phase 4")
            }
        }
    }
}

@Composable
private fun Soon(message: String) =
    Box(Modifier.fillMaxSize().padding(24.dp), Alignment.Center) { Text(message) }
EOF

cat > "$K/ui/Screens.kt" <<'EOF'
package com.ascend.launcher.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.ascend.launcher.LauncherState

@Composable
fun PlayScreen(state: LauncherState, onAccount: (Int) -> Unit) {
    val instance = state.instances[state.selected]
    var notice by remember { mutableStateOf(false) }
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(20.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            state.accounts.forEachIndexed { i, name ->
                FilterChip(selected = i == state.account, onClick = { onAccount(i) },
                    label = { Text(name) })
            }
        }
        Card(Modifier.fillMaxWidth()) {
            val low = MaterialTheme.colorScheme.primary
            val top = MaterialTheme.colorScheme.secondary
            Canvas(Modifier.fillMaxWidth().height(160.dp)) {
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
        if (notice) Text("Launching isn’t built yet. It arrives in Phase 4.")
    }
}

@Composable
fun InstancesScreen(state: LauncherState, onPick: (Int) -> Unit) {
    LazyColumn(
        contentPadding = PaddingValues(20.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        itemsIndexed(state.instances) { i, item ->
            OutlinedCard(onClick = { onPick(i) }, modifier = Modifier.fillMaxWidth()) {
                ListItem(
                    headlineContent = { Text(item.name) },
                    supportingContent = { Text("${item.version}, ${item.loader}") },
                )
            }
        }
    }
}
EOF

chmod +x gradlew
./gradlew assembleDebug --no-daemon

APK="$P/app/build/outputs/apk/debug/app-debug.apk"
if [ -d "$HOME/storage/downloads" ]; then
  cp "$APK" "$HOME/storage/downloads/ascend.apk"
  echo "Done: install ascend.apk from your Downloads folder"
else
  echo "Done: $APK"
fi
