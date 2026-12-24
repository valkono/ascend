#!/usr/bin/env bash
# Custom background. Run after glass.sh
set -e
P="$HOME/ascend"
UI="$P/app/src/main/java/com/ascend/launcher/ui"

sed -i 's/Tab\.Settings -> Soon.*/Tab.Settings -> BackgroundSettings()/' "$UI/App.kt"
sed -i 's/^ *CompositionLocalProvider(LocalContentColor/            Wallpaper()\n&/' "$UI/Theme.kt"

cat > "$UI/Wallpaper.kt" <<'EOF'
package com.ascend.launcher.ui

import android.content.Context
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.net.Uri
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private object Background {
    var image by mutableStateOf<ImageBitmap?>(null)
    var dim by mutableStateOf(0.35f)
}

private fun file(c: Context) = File(c.filesDir, "background")
private fun prefs(c: Context) = c.getSharedPreferences("look", 0)

private fun decode(f: File): ImageBitmap? = runCatching {
    if (Build.VERSION.SDK_INT >= 28) {
        ImageDecoder.decodeBitmap(ImageDecoder.createSource(f)) { d, info, _ ->
            var sample = 1
            while (maxOf(info.size.width, info.size.height) / sample > 2400) sample *= 2
            d.setTargetSampleSize(sample)
        }.asImageBitmap()
    } else {
        val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(f.path, o)
        var sample = 1
        while (maxOf(o.outWidth, o.outHeight) / sample > 2400) sample *= 2
        BitmapFactory.decodeFile(f.path,
            BitmapFactory.Options().apply { inSampleSize = sample })?.asImageBitmap()
    }
}.getOrNull()

private fun import(c: Context, uri: Uri): ImageBitmap? = runCatching {
    val temp = File(c.filesDir, "background.tmp")
    c.contentResolver.openInputStream(uri)!!.use { input ->
        temp.outputStream().use { input.copyTo(it) }
    }
    decode(temp)?.also { temp.renameTo(file(c)) }
}.getOrNull()

@Composable
fun Wallpaper() {
    val context = LocalContext.current
    LaunchedEffect(Unit) {
        Background.dim = prefs(context).getFloat("dim", 0.35f)
        Background.image = withContext(Dispatchers.IO) { decode(file(context)) }
    }
    Background.image?.let {
        Image(it, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
        Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = Background.dim)))
    }
}

@Composable
fun BackgroundSettings() {
    val context = LocalContext.current
    val scope = rememb
