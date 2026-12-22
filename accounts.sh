#!/usr/bin/env bash
# Phase 2a: accounts. Run after ascend-setup.sh
set -e
P="$HOME/ascend"
K="$P/app/src/main/java/com/ascend/launcher"
M="$P/app/src/main/AndroidManifest.xml"
mkdir -p "$K/auth"

sed -i 's|<application |<uses-permission android:name="android.permission.INTERNET" />\n    <application android:allowBackup="false" |' "$M"
sed -i '/Row(horizontalArrangement/,/^        Card(/{/^        Card(/!d}' "$K/ui/Screens.kt"
sed -i 's/Tab.Play -> PlayScreen(state, vm::selectAccount)/Tab.Play -> Column { AccountBar(); PlayScreen(state, vm::selectAccount) }/' "$K/ui/App.kt"
sed -i 's/NavigationBar {/NavigationBar(windowInsets = NavigationBarDefaults.windowInsets.add(WindowInsets(left = 8.dp, right = 8.dp))) {/' "$K/ui/App.kt"

cat > "$K/auth/Auth.kt" <<'EOF'
package com.ascend.launcher.auth

import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.UUID
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject

data class Account(val type: String, val name: String, val uuid: String,
    val token: String = "", val refresh: String = "")

data class DeviceCode(val code: String, val url: String)

fun interface AuthProvider { suspend fun signIn(): Account }

class OfflineAuth(private val name: String) : AuthProvider {
    override suspend fun signIn(): Account {
        require(name.matches(Regex("[A-Za-z0-9_]{3,16}"))) { "Use 3 to 16 letters, numbers or _" }
        val id = UUID.nameUUIDFromBytes("OfflinePlayer:$name".toByteArray())
        return Account("Offline", name, id.toString().replace("-", ""))
    }
}

class ElyAuth(private val user: String, private val password: String,
    private val code: String) : AuthProvider {
    override suspend fun signIn(): Account {
        val body = JSONObject()
            .put("username", user)
            .put("password", if (code.isBlank()) password else "$password:$code")
            .put("clientToken", UUID.randomUUID().toString())
        val r = http("https://authserver.ely.by/auth/authenticate", body.toString())
        if (r.code != 200) error(r.body.optString("errorMessage", "Ely.by sign-in failed"))
        val p = r.body.getJSONObject("selectedProfile")
        return Account("Ely.by", p.getString("name"), p.getString("id"),
            r.body.getString("accessToken"))
    }
}

class MicrosoftAuth(private val clientId: String,
    private val onCode: (DeviceCode) -> Unit) : AuthProvider {
    private val base = "https://login.microsoftonline.com/consumers/oauth2/v2.0"
    private val formType = "application/x-www-form-urlencoded"

    override suspend fun signIn(): Account {
        require(clientId.isNotBlank()) { "Paste your Azure client ID first" }
        val d = http("$base/devicecode", form("client_id" to clientId,
            "scope" to "XboxLive.signin offline_access"), formType).ok("Microsoft")
        onCode(DeviceCode(d.getString("user_code"), d.getString("verification_uri")))
        var wait = d.optLong("interval", 5)
        val end = System.currentTimeMillis() + d.getLong("expires_in") * 1000
        while (System.currentTimeMillis() < end) {
            delay(wait * 1000)
            val r = try {
                http("$base/token", form("client_id" to clientId,
                    "grant_type" to "urn:ietf:params:oauth:grant-type:device_code",
                    "device_code" to d.getString("device_code")), formType)
            } catch (e: java.io.IOException) { continue }
            if (r.code == 200) return minecraft(r.body)
            when (r.body.optString("error")) {
                "authorization_pending" -> {}
                "slow_down" -> wait += 5
                else -> error(r.body.optString("error_description", "Sign-in failed"))
            }
        }
        error("The code expired. Try again.")
    }

    private suspend fun minecraft(ms: JSONObject): Account {
        val xbl = http("https://user.auth.xboxlive.com/user/authenticate", JSONObject()
            .put("Properties", JSONObject().put("AuthMethod", "RPS")
                .put("SiteName", "user.auth.xboxlive.com")
                .put("RpsTicket", "d=" + ms.getString("access_token")))
            .put("RelyingParty", "http://auth.xboxlive.com")
            .put("TokenType", "JWT").toString()).ok("Xbox Live")
        val x = http("https://xsts.auth.xboxlive.com/xsts/authorize", JSONObject()
            .put("Properties", JSONObject().put("SandboxId", "RETAIL")
                .put("UserTokens", JSONArray().put(xbl.getString("Token"))))
            .put("RelyingParty", "rp://api.minecraftservices.com/")
            .put("TokenType", "JWT").toString())
        when (x.body.optLong("XErr")) {
            2148916233L -> error("Create an Xbox profile for this account first")
            2148916238L -> error("Child accounts must be added to a Microsoft family")
        }
        val xsts = x.ok("Xbox security")
        val hash = xsts.getJSONObject("DisplayClaims").getJSONArray("xui")
            .getJSONObject(0).getString("uhs")
        val mc = http("https://api.minecraftservices.com/authentication/login_with_xbox",
            JSONObject().put("identityToken", "XBL3.0 x=$hash;${xsts.getString("Token")}")
                .toString()).ok("Minecraft (is your app approved?)")
        val token = mc.getString("access_token")
        val profile = http("https://api.minecraftservices.com/minecraft/profile", bearer = token)
        if (profile.code == 404) error("No Java Edition profile on this account")
        val p = profile.ok("Profile")
        return Account("Microsoft", p.getString("name"), p.getString("id"),
            token, ms.getString("refresh_token"))
    }
}

private class Reply(val code: Int, val body: JSONObject) {
    fun ok(step: String): JSONObject =
        if (code in 200..299) body else error("$step failed (HTTP $code)")
}

private fun form(vararg p: Pair<String, String>) =
    p.joinToString("&") { "${it.first}=${URLEncoder.encode(it.second, "UTF-8")}" }

private suspend fun http(url: String, body: String? = null,
    type: String = "application/json", bearer: String? = null) = withContext(Dispatchers.IO) {
    val c = URL(url).openConnection() as HttpURLConnection
    c.connectTimeout = 15000
    c.readTimeout = 15000
    c.setRequestProperty("Accept", "application/json")
    if (bearer != null) c.setRequestProperty("Authorization", "Bearer $bearer")
    if (body != null) {
        c.doOutput = true
        c.setRequestProperty("Content-Type", type)
        c.outputStream.use { it.write(body.toByteArray()) }
    }
    val status = c.responseCode
    val text = (if (status < 400) c.inputStream else c.errorStream)
        ?.bufferedReader()?.use { it.readText() }.orEmpty()
    Reply(status, runCatching { JSONObject(text) }.getOrDefault(JSONObject()))
}
EOF

cat > "$K/auth/AccountStore.kt" <<'EOF'
package com.ascend.launcher.auth

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import org.json.JSONArray
import org.json.JSONObject

class AccountStore(context: Context) {
    val prefs = context.getSharedPreferences("accounts", Context.MODE_PRIVATE)

    private fun key(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getKey("ascend", null) as? SecretKey)?.let { return it }
        val g = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        g.init(KeyGenParameterSpec.Builder("ascend",
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
        return g.generateKey()
    }

    fun save(list: List<Account>) {
        val json = JSONArray(list.map {
            JSONObject().put("type", it.type).put("name", it.name).put("uuid", it.uuid)
                .put("token", it.token).put("refresh", it.refresh)
        })
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.ENCRYPT_MODE, key())
        val data = c.iv + c.doFinal(json.toString().toByteArray())
        prefs.edit().putString("data", Base64.encodeToString(data, Base64.NO_WRAP)).apply()
    }

    fun load(): List<Account> = runCatching {
        val data = Base64.decode(prefs.getString("data", null)!!, Base64.NO_WRAP)
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, data, 0, 12))
        val a = JSONArray(String(c.doFinal(data, 12, data.size - 12)))
        List(a.length()) { i ->
            val o = a.getJSONObject(i)
            Account(o.getString("type"), o.getString("name"), o.getString("uuid"),
                o.getString("token"), o.getString("refresh"))
        }
    }.getOrDefault(emptyList())
}
EOF

cat > "$K/ui/Accounts.kt" <<'EOF'
package com.ascend.launcher.ui

import android.app.Application
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import com.ascend.launcher.auth.*
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

class AccountsViewModel(app: Application) : AndroidViewModel(app) {
    private val store = AccountStore(app)
    var accounts by mutableStateOf(store.load())
        private set
    var selected by mutableStateOf(store.prefs.getInt("selected", 0))
        private set
    var clientId by mutableStateOf(store.prefs.getString("clientId", "").orEmpty())
    var code by mutableStateOf<DeviceCode?>(null)
    var error by mutableStateOf<String?>(null)
    var busy by mutableStateOf(false)
    private var job: Job? = null

    fun select(i: Int) {
        selected = i
        store.prefs.edit().putInt("selected", i).apply()
    }

    fun signIn(provider: AuthProvider, done: () -> Unit) {
        store.prefs.edit().putString("clientId", clientId).apply()
        busy = true
        error = null
        job = viewModelScope.launch {
            try {
                val a = provider.signIn()
                accounts = accounts.filterNot { it.type == a.type && it.uuid == a.uuid } + a
                store.save(accounts)
                select(accounts.lastIndex)
                reset()
                done()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                error = e.message ?: "Sign-in failed"
                busy = false
                code = null
            }
        }
    }

    fun reset() {
        busy = false
        code = null
        error = null
    }

    fun cancel() {
        job?.cancel()
        reset()
    }

    fun remove() {
        accounts = accounts.filterIndexed { i, _ -> i != selected }
        store.save(accounts)
        select(0)
    }
}

@Composable
fun AccountBar(vm: AccountsViewModel = viewModel()) {
    var adding by rememberSaveable { mutableStateOf(false) }
    Column(Modifier.padding(horizontal = 20.dp)) {
        Row(Modifier.horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            vm.accounts.forEachIndexed { i, a ->
                FilterChip(selected = i == vm.selected, onClick = { vm.select(i) },
                    label = { Text(a.name) })
            }
            AssistChip(onClick = { adding = true }, label = { Text("Add account") })
        }
        vm.accounts.getOrNull(vm.selected)?.let { a ->
            val verified = vm.accounts.any { it.type == "Microsoft" }
            Text("${a.type} account" +
                if (verified) "" else ". Needs a Microsoft sign-in before it can play.")
            TextButton(onClick = vm::remove) { Text("Remove account") }
        }
    }
    if (adding) AddDialog(vm) { adding = false }
}

@Composable
private fun AddDialog(vm: AccountsViewModel, close: () -> Unit) {
    var type by rememberSaveable { mutableStateOf("Offline") }
    var user by rememberSaveable { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var otp by remember { mutableStateOf("") }
    val browser = LocalUriHandler.current
    val dismiss = { vm.cancel(); close() }
    AlertDialog(
        onDismissRequest = dismiss,
        title = { Text("Add account") },
        confirmButton = {
            TextButton(enabled = !vm.busy, onClick = {
                val provider = when (type) {
                    "Microsoft" -> MicrosoftAuth(vm.clientId.trim()) { vm.code = it }
                    "Ely.by" -> ElyAuth(user.trim(), password, otp.trim())
                    else -> OfflineAuth(user.trim())
                }
                vm.signIn(provider, close)
            }) { Text(if (vm.busy) "Signing in…" else "Add account") }
        },
        dismissButton = { TextButton(onClick = dismiss) { Text("Cancel") } },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    listOf("Microsoft", "Ely.by", "Offline").forEach {
                        FilterChip(selected = type == it, enabled = !vm.busy,
                            onClick = { type = it; vm.reset() }, label = { Text(it) })
                    }
                }
                if (type == "Microsoft") {
                    OutlinedTextField(vm.clientId, { vm.clientId = it },
                        label = { Text("Azure client ID") }, singleLine = true)
                } else {
                    OutlinedTextField(user, { user = it },
                        label = { Text("Username") }, singleLine = true)
                }
                if (type == "Ely.by") {
                    OutlinedTextField(password, { password = it },
                        label = { Text("Password") }, singleLine = true,
                        visualTransformation = PasswordVisualTransformation())
                    OutlinedTextField(otp, { otp = it },
                        label = { Text("2FA code, if you use one") }, singleLine = true)
                }
                vm.code?.let { c ->
                    SelectionContainer {
                        Text(c.code, style = MaterialTheme.typography.headlineMedium)
                    }
                    Button(onClick = { browser.openUri(c.url) }) { Text("Open sign-in page") }
                }
                vm.error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            }
        },
    )
}
EOF

cd "$P"
./gradlew assembleDebug --no-daemon
