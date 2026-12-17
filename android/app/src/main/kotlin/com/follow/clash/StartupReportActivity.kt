package com.follow.clash

import android.app.Activity
import android.app.ActivityManager
import android.content.ClipData
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.Process
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.core.content.FileProvider
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.InputStream
import java.io.OutputStream
import java.time.Instant
import java.util.concurrent.TimeUnit
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

class StartupReportActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val padding = (20 * resources.displayMetrics.density).toInt()
        val content = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(padding, padding, padding, padding)
        }
        content.setOnApplyWindowInsetsListener { view, insets ->
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val bars = insets.getInsets(android.view.WindowInsets.Type.systemBars())
                view.setPadding(padding + bars.left, padding + bars.top, padding + bars.right, padding + bars.bottom)
            }
            insets
        }
        content.addView(TextView(this).apply { setText(R.string.startup_report_description) })
        val share = Button(this).apply {
            setText(R.string.startup_report_share)
            isEnabled = false
        }
        content.addView(share)
        val details = TextView(this).apply {
            setText(R.string.startup_report_loading)
            setTextIsSelectable(true)
        }
        content.addView(ScrollView(this).apply { addView(details) }, LinearLayout.LayoutParams(-1, 0, 1f))
        setContentView(content)
        Thread({
            val report = runCatching { collectReport() }
            runOnUiThread {
                if (isFinishing || isDestroyed) return@runOnUiThread
                report.fold(
                    onSuccess = { (file, text) ->
                        details.text = text
                        share.isEnabled = true
                        share.setOnClickListener { shareReport(file) }
                    },
                    onFailure = { error -> details.text = getString(R.string.startup_report_failed, error.toString()) },
                )
            }
        }, "StartupReport").start()
    }

    private fun collectReport(): Pair<File, String> {
        val directory = File(cacheDir, "startup_reports").apply { mkdirs() }
        val text = StringBuilder().apply {
            @Suppress("DEPRECATION")
            val info = packageManager.getPackageInfo(packageName, 0)
            appendLine("Package: $packageName")
            appendLine("Version: ${info.versionName}")
            appendLine("Android: ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})")
            appendLine("Device: ${Build.MANUFACTURER} ${Build.MODEL}")
            appendLine("ABIs: ${Build.SUPPORTED_ABIS.joinToString()}")
        }
        val archive = File.createTempFile("startup-report-", ".zip", directory)
        ZipOutputStream(archive.outputStream()).use { zip ->
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val manager = requireNotNull(getSystemService(ActivityManager::class.java))
                val exits = manager.getHistoricalProcessExitReasons(packageName, 0, 8)
                if (exits.isEmpty()) text.appendLine("No historical exit records available.")
                for ((index, exit) in exits.withIndex()) {
                    text.appendLine()
                    text.appendLine("Exit $index: ${Instant.ofEpochMilli(exit.timestamp)}")
                    text.appendLine("Process: ${exit.processName}, pid=${exit.pid}")
                    text.appendLine("Reason: ${exit.reason}, status=${exit.status}, importance=${exit.importance}")
                    text.appendLine("PSS: ${exit.pss} KiB, RSS: ${exit.rss} KiB")
                    text.appendLine("Description: ${exit.description}")
                    runCatching {
                        exit.traceInputStream?.use { stream ->
                            val extension = if (exit.reason == android.app.ApplicationExitInfo.REASON_CRASH_NATIVE) "pb" else "txt"
                            zip.putNextEntry(ZipEntry("exit-$index.$extension"))
                            val limit = 2 * 1024 * 1024
                            val copied = copyLimited(stream, zip, limit)
                            zip.closeEntry()
                            text.appendLine("Trace: exit-$index.$extension${if (copied == limit) " (size limit reached)" else ""}")
                        }
                    }.onFailure { text.appendLine("Trace unavailable: $it") }
                }
                val crashLog = File.createTempFile("crash-", ".txt", directory)
                runCatching {
                    val process = ProcessBuilder("logcat", "-d", "-b", "crash", "-t", "300", "--uid=${Process.myUid()}")
                        .redirectErrorStream(true)
                        .redirectOutput(crashLog)
                        .start()
                    if (!process.waitFor(3, TimeUnit.SECONDS)) {
                        process.destroyForcibly()
                        process.waitFor(1, TimeUnit.SECONDS)
                    }
                    text.appendLine()
                    text.appendLine("Crash log (this app UID only):")
                    crashLog.inputStream().use { stream ->
                        val bytes = ByteArrayOutputStream()
                        copyLimited(stream, bytes, 128 * 1024)
                        text.appendLine(bytes.toString(Charsets.UTF_8.name()))
                    }
                }.onFailure { text.appendLine("Crash log unavailable: $it") }
                crashLog.delete()
            } else {
                text.appendLine("Historical exit records require Android 11 or later.")
            }
            zip.putNextEntry(ZipEntry("report.txt"))
            zip.write(text.toString().toByteArray(Charsets.UTF_8))
            zip.closeEntry()
        }
        return archive to text.toString()
    }

    private fun shareReport(file: File) {
        val uri = FileProvider.getUriForFile(this, "$packageName.startup-reports", file)
        val send = Intent(Intent.ACTION_SEND).apply {
            type = "application/zip"
            putExtra(Intent.EXTRA_STREAM, uri)
            clipData = ClipData.newRawUri(getString(R.string.startup_report_title), uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(Intent.createChooser(send, getString(R.string.startup_report_share)))
    }

    private fun copyLimited(input: InputStream, output: OutputStream, limit: Int): Int {
        val buffer = ByteArray(8192)
        var remaining = limit
        while (remaining > 0) {
            val count = input.read(buffer, 0, minOf(buffer.size, remaining))
            if (count < 0) break
            output.write(buffer, 0, count)
            remaining -= count
        }
        return limit - remaining
    }
}
