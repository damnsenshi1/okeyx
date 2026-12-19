package com.senshilabs.okeyx_mobile

import android.content.Intent
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        @Volatile var inForeground = false
        /** Yerel (yedek) bildirime dokunuldu: Flutter açılınca alır ve ilgili yere gider. */
        @Volatile var pendingTap: Map<String, String>? = null
    }

    private fun captureTap(i: Intent?) {
        val nid = i?.getStringExtra("okx_nid") ?: return
        pendingTap = mapOf(
            "nid" to nid,
            "kind" to (i.getStringExtra("okx_kind") ?: ""),
            "from_id" to (i.getStringExtra("okx_from") ?: ""),
            "room_id" to (i.getStringExtra("okx_room") ?: ""),
            "ticket_id" to (i.getStringExtra("okx_ticket") ?: ""),
        )
        i.removeExtra("okx_nid")
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureTap(intent)
    }

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        captureTap(intent)
        try { OkxNotifyWorker.schedule(this) } catch (e: Exception) { }
        // İzinler artık uygulama içindeki açıklamalı "İzinler" ekranından
        // tek seferde istenir (sebebi söylenmeden çıkan sistem penceresi yok).
    }

    private var pendingPerm: MethodChannel.Result? = null

    private fun granted(p: String) = checkSelfPermission(p) == android.content.pm.PackageManager.PERMISSION_GRANTED

    private fun permState(): Map<String, Boolean> = mapOf(
        "notifications" to (android.os.Build.VERSION.SDK_INT < 33 || granted(android.Manifest.permission.POST_NOTIFICATIONS)),
        "microphone" to granted(android.Manifest.permission.RECORD_AUDIO),
        "install" to (android.os.Build.VERSION.SDK_INT < 26 || packageManager.canRequestPackageInstalls()),
    )

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 4402) {
            pendingPerm?.success(permState())
            pendingPerm = null
        }
    }

    override fun onResume() { super.onResume(); inForeground = true }
    override fun onPause() { inForeground = false; super.onPause() }

    private val shareChannel = "com.senshilabs.okeyx_mobile/share"

    /// Mikrofon açılınca Android sesi ahizeye alır. Kulaklık yoksa hoparlöre kilitle.
    /// Görüşme moduna geçme: o mod oyun müziğini keser.
    private fun forceLoudspeaker(on: Boolean) {
        try {
            val am = getSystemService(AUDIO_SERVICE) as android.media.AudioManager
            if (!on) {
                if (android.os.Build.VERSION.SDK_INT >= 31) {
                    try { am.clearCommunicationDevice() } catch (_: Exception) {}
                }
                @Suppress("DEPRECATION")
                am.isSpeakerphoneOn = false
                return
            }
            val outputs = am.getDevices(android.media.AudioManager.GET_DEVICES_OUTPUTS)
            val headset = outputs.any {
                val t = it.type
                t == android.media.AudioDeviceInfo.TYPE_WIRED_HEADSET ||
                    t == android.media.AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
                    t == android.media.AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
                    t == android.media.AudioDeviceInfo.TYPE_BLUETOOTH_SCO ||
                    t == android.media.AudioDeviceInfo.TYPE_USB_HEADSET
            }
            if (headset) return
            if (android.os.Build.VERSION.SDK_INT >= 31) {
                val speaker = am.availableCommunicationDevices.firstOrNull {
                    it.type == android.media.AudioDeviceInfo.TYPE_BUILTIN_SPEAKER
                }
                if (speaker != null) am.setCommunicationDevice(speaker)
            }
            @Suppress("DEPRECATION")
            am.isSpeakerphoneOn = true
        } catch (_: Exception) {}
    }

    /// Android 11+: uygulamanın önceki kapanışları (çökme, yerel çökme, donma, bellek).
    /// Dart tarafı bunları yakalayamaz; bir sonraki açılışta bir kez raporlanır.
    private fun lastExits(): List<Map<String, Any?>> {
        if (android.os.Build.VERSION.SDK_INT < 30) return emptyList()
        return try {
            val prefs = getSharedPreferences("okx_exit", MODE_PRIVATE)
            val seen = prefs.getLong("seen_ts", 0L)
            val am = getSystemService(android.app.ActivityManager::class.java) ?: return emptyList()
            val wanted = setOf(
                android.app.ApplicationExitInfo.REASON_CRASH,
                android.app.ApplicationExitInfo.REASON_CRASH_NATIVE,
                android.app.ApplicationExitInfo.REASON_ANR,
                android.app.ApplicationExitInfo.REASON_LOW_MEMORY,
                android.app.ApplicationExitInfo.REASON_INITIALIZATION_FAILURE,
            )
            val list = am.getHistoricalProcessExitReasons(packageName, 0, 5)
                .filter { it.timestamp > seen && it.reason in wanted }
            if (list.isNotEmpty()) prefs.edit().putLong("seen_ts", list.maxOf { it.timestamp }).apply()
            list.map { e ->
                var trace = ""
                if (e.reason == android.app.ApplicationExitInfo.REASON_ANR) {
                    try { trace = e.traceInputStream?.bufferedReader()?.use { r -> r.readText().take(4000) } ?: "" } catch (ex: Exception) { }
                }
                mapOf(
                    "reason" to e.reason,
                    "description" to (e.description ?: ""),
                    "timestamp" to e.timestamp,
                    "status" to e.status,
                    "importance" to e.importance,
                    "pss_kb" to e.pss,
                    "rss_kb" to e.rss,
                    "device" to "${android.os.Build.MANUFACTURER} ${android.os.Build.MODEL} (Android ${android.os.Build.VERSION.RELEASE})",
                    "trace" to trace,
                )
            }
        } catch (e: Exception) { emptyList() }
    }

    // ───── Google Play Games (madde 1) ─────
    private var pgsReady = false
    private fun pgsAppId(): String = try { getString(R.string.game_services_project_id).trim() } catch (e: Exception) { "" }
    private fun pgsInit(): Boolean {
        if (pgsAppId().isEmpty()) return false
        if (!pgsReady) {
            try { com.google.android.gms.games.PlayGamesSdk.initialize(applicationContext); pgsReady = true } catch (e: Exception) { return false }
        }
        return true
    }

    private fun pgsPlayer(serverClientId: String?, result: MethodChannel.Result) {
        val players = com.google.android.gms.games.PlayGames.getPlayersClient(this)
        players.currentPlayer.addOnCompleteListener { pt ->
            val p = if (pt.isSuccessful) pt.result else null
            val base = mutableMapOf<String, Any?>("signed_in" to true, "player_id" to p?.playerId, "name" to p?.displayName)
            if (serverClientId.isNullOrBlank()) { result.success(base); return@addOnCompleteListener }
            com.google.android.gms.games.PlayGames.getGamesSignInClient(this)
                .requestServerSideAccess(serverClientId, false)
                .addOnCompleteListener { ct ->
                    if (ct.isSuccessful) base["server_auth_code"] = ct.result
                    else base["code_error"] = ct.exception?.message ?: "server_access_failed"
                    result.success(base)
                }
        }
    }

    private fun handlePlayGames(call: io.flutter.plugin.common.MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "available" -> result.success(pgsAppId().isNotEmpty())
            "signIn" -> {
                if (!pgsInit()) { result.success(mapOf("signed_in" to false, "error" to "not_configured")); return }
                val serverClientId = call.argument<String>("serverClientId")
                val client = com.google.android.gms.games.PlayGames.getGamesSignInClient(this)
                client.isAuthenticated.addOnCompleteListener { t ->
                    val ok = t.isSuccessful && t.result.isAuthenticated
                    if (ok) { pgsPlayer(serverClientId, result); return@addOnCompleteListener }
                    if (call.argument<Boolean>("silent") == true) { result.success(mapOf("signed_in" to false)); return@addOnCompleteListener }
                    client.signIn().addOnCompleteListener { s ->
                        if (s.isSuccessful && s.result.isAuthenticated) pgsPlayer(serverClientId, result)
                        else result.success(mapOf("signed_in" to false, "error" to (s.exception?.message ?: "cancelled")))
                    }
                }
            }
            else -> result.notImplemented()
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "okeyx/play_games").setMethodCallHandler { call, result ->
            try { handlePlayGames(call, result) } catch (e: Exception) { result.success(mapOf("signed_in" to false, "error" to (e.message ?: "error"))) }
        }
        // Bildirim kanalı en baştan hazır olsun: Firebase arka plan bildirimleri bu kanala düşer.
        try { OkxNotifyWorker.ensureChannel(applicationContext) } catch (e: Exception) { }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, shareChannel).setMethodCallHandler { call, result ->
            // Uygulama içi güncelleme: önbellek klasörü, kurulum izni ve APK kurulumu.
            when (call.method) {
                "cacheDir" -> { result.success(cacheDir.absolutePath); return@setMethodCallHandler }
                "lastExits" -> { result.success(lastExits()); return@setMethodCallHandler }
                "permState" -> { result.success(permState()); return@setMethodCallHandler }
                "requestRuntimePerms" -> {
                    val wanted = mutableListOf<String>()
                    if (android.os.Build.VERSION.SDK_INT >= 33 && !granted(android.Manifest.permission.POST_NOTIFICATIONS)) wanted.add(android.Manifest.permission.POST_NOTIFICATIONS)
                    if (!granted(android.Manifest.permission.RECORD_AUDIO)) wanted.add(android.Manifest.permission.RECORD_AUDIO)
                    if (wanted.isEmpty()) { result.success(permState()); return@setMethodCallHandler }
                    pendingPerm?.success(permState())
                    pendingPerm = result
                    requestPermissions(wanted.toTypedArray(), 4402)
                    return@setMethodCallHandler
                }
                "openAppSettings" -> {
                    try {
                        startActivity(Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, android.net.Uri.parse("package:$packageName")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success(true)
                    } catch (e: Exception) { result.success(false) }
                    return@setMethodCallHandler
                }
                "forceLoudspeaker" -> {
                    forceLoudspeaker(true)
                    result.success(true)
                    return@setMethodCallHandler
                }
                "clearLoudspeaker" -> {
                    forceLoudspeaker(false)
                    result.success(true)
                    return@setMethodCallHandler
                }
                "vibrate" -> {
                    // Gerçek titreşim motoru: sistemin "dokunma titreşimi" ayarı
                    // kapalı olsa da oyun uyarıları titreşsin.
                    try {
                        val ms = (call.argument<Int>("ms") ?: 30).toLong().coerceIn(5L, 1000L)
                        val amp = call.argument<Int>("amp") ?: -1
                        val vib: android.os.Vibrator? = if (android.os.Build.VERSION.SDK_INT >= 31) {
                            (getSystemService(android.os.VibratorManager::class.java))?.defaultVibrator
                        } else {
                            @Suppress("DEPRECATION")
                            getSystemService(VIBRATOR_SERVICE) as? android.os.Vibrator
                        }
                        if (vib != null && vib.hasVibrator()) {
                            if (android.os.Build.VERSION.SDK_INT >= 26) {
                                val a = if (amp in 1..255) amp else android.os.VibrationEffect.DEFAULT_AMPLITUDE
                                vib.vibrate(android.os.VibrationEffect.createOneShot(ms, a))
                            } else {
                                @Suppress("DEPRECATION")
                                vib.vibrate(ms)
                            }
                            result.success(true)
                        } else {
                            result.success(false)
                        }
                    } catch (e: Exception) { result.success(false) }
                    return@setMethodCallHandler
                }
                "takePushTap" -> {
                    val t = pendingTap; pendingTap = null
                    result.success(t); return@setMethodCallHandler
                }
                "showNotification" -> {
                    // Oyun açıkken gelen anlık bildirim: Android bunu kendisi göstermez.
                    OkxNotifyWorker.ensureChannel(applicationContext)
                    val title = call.argument<String>("title") ?: "OKEYX"
                    val body = call.argument<String>("body") ?: ""
                    OkxNotifyWorker.notify(applicationContext, (title + body).hashCode(), title, body)
                    result.success(true); return@setMethodCallHandler
                }
                "integrityToken" -> {
                    // Play Integrity (yumuşak mod): hata olursa oyun etkilenmez.
                    try {
                        val nonce = call.argument<String>("nonce") ?: ""
                        val cp = (call.argument<Number>("cloudProject") ?: 0).toLong()
                        val builder = com.google.android.play.core.integrity.IntegrityTokenRequest.builder().setNonce(nonce)
                        if (cp > 0L) builder.setCloudProjectNumber(cp)
                        com.google.android.play.core.integrity.IntegrityManagerFactory.create(applicationContext)
                            .requestIntegrityToken(builder.build())
                            .addOnSuccessListener { r -> result.success(r.token()) }
                            .addOnFailureListener { e -> result.error("integrity", e.message ?: "failed", null) }
                    } catch (e: Exception) {
                        result.error("integrity", e.message ?: "failed", null)
                    }
                    return@setMethodCallHandler
                }
                "isEmulator" -> {
                    val b = android.os.Build.FINGERPRINT + " " + android.os.Build.MODEL + " " + android.os.Build.PRODUCT + " " + android.os.Build.HARDWARE
                    val emu = b.contains("generic") || b.contains("emulator") || b.contains("Emulator") ||
                        b.contains("sdk_gphone") || b.contains("google_sdk") || b.contains("goldfish") || b.contains("ranchu")
                    result.success(emu); return@setMethodCallHandler
                }
                "androidId" -> {
                    val id = android.provider.Settings.Secure.getString(contentResolver, android.provider.Settings.Secure.ANDROID_ID)
                    result.success(id); return@setMethodCallHandler
                }
                "canInstall" -> {
                    val ok = if (android.os.Build.VERSION.SDK_INT >= 26) packageManager.canRequestPackageInstalls() else true
                    result.success(ok); return@setMethodCallHandler
                }
                "openInstallSettings" -> {
                    try {
                        if (android.os.Build.VERSION.SDK_INT >= 26) {
                            startActivity(Intent(android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, android.net.Uri.parse("package:$packageName")))
                        }
                        result.success(true)
                    } catch (e: Exception) { result.error("settings_failed", e.message, null) }
                    return@setMethodCallHandler
                }
                "installApk" -> {
                    try {
                        val file = File(call.argument<String>("path") ?: "")
                        if (!file.exists()) { result.error("missing_file", "APK bulunamadı", null); return@setMethodCallHandler }
                        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
                        val intent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(uri, "application/vnd.android.package-archive")
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) { result.error("install_failed", e.message, null) }
                    return@setMethodCallHandler
                }
            }
            if (call.method != "shareImage") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            try {
                val path = call.argument<String>("path")
                if (path.isNullOrBlank()) {
                    result.error("missing_path", "Paylaşılacak dosya yolu boş.", null)
                    return@setMethodCallHandler
                }
                val src = File(path)
                if (!src.exists()) {
                    result.error("missing_file", "Paylaşım görseli bulunamadı.", null)
                    return@setMethodCallHandler
                }
                // Dart'ın geçici klasörü (code_cache) FileProvider'da tanımlı değil:
                // görsel paylaşılabilir cache/share klasörüne kopyalanır.
                val dir = File(cacheDir, "share").apply { mkdirs() }
                dir.listFiles()?.forEach { if (System.currentTimeMillis() - it.lastModified() > 3600_000L) it.delete() }
                val file = File(dir, src.name)
                src.copyTo(file, overwrite = true)
                val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
                val sendIntent = Intent(Intent.ACTION_SEND).apply {
                    type = "image/png"
                    putExtra(Intent.EXTRA_STREAM, uri)
                    putExtra(Intent.EXTRA_TEXT, call.argument<String>("text") ?: "OkeyX 101")
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                val chooserTitle = call.argument<String>("chooserTitle") ?: "OkeyX ile paylaş"
                startActivity(Intent.createChooser(sendIntent, chooserTitle))
                result.success(true)
            } catch (e: Exception) {
                result.error("share_failed", e.message ?: "Paylaşım başlatılamadı.", null)
            }
        }
    }
}