package com.thrivestorm2.voicemapper.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.LocalCafe
import androidx.compose.material.icons.filled.MedicalServices
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.outlined.Mic
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.thrivestorm2.voicemapper.VoiceModel
import com.thrivestorm2.voicemapper.core.analysis.QualitySummary
import com.thrivestorm2.voicemapper.core.analysis.SickDay
import com.thrivestorm2.voicemapper.core.dsp.VoiceQuality
import kotlinx.coroutines.delay
import java.time.Instant

private const val CHECK_TICK = 0.1

/** Port of iOS `SickDayCard`: top of Exercises while sick day mode is on (S20). */
@Composable
fun SickDayCard(model: VoiceModel) {
    val prefs = model.prefs
    val since = Instant.ofEpochMilli((prefs.sickSince * 1000).toLong())
    val day = SickDay.day(since)
    val muted = MaterialTheme.colorScheme.onSurfaceVariant
    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(Icons.Filled.LocalCafe, null)
            Text("Sick day mode · day $day", style = MaterialTheme.typography.titleMedium)
        }
        Text("Gentle exercises only, no pitch targets, and a ${SickDay.CAP_MINUTES}-minute cap. A cold can swell the vocal folds and lower or narrow your range for a while: that's the illness, not lost progress.",
            style = MaterialTheme.typography.bodyMedium, color = muted)
        if (day >= SickDay.LONG_ILLNESS_DAYS) {
            Row(Modifier.fillMaxWidth().background(Color(0xFFFF9500).copy(alpha = 0.15f), RoundedCornerShape(10.dp)).padding(10.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Icon(Icons.Filled.MedicalServices, null)
                Text("You've been in sick day mode for $day days. If you're still hoarse after ${SickDay.HOARSENESS_WEEKS} weeks, see a doctor. See one sooner if you have pain, trouble breathing or swallowing, or cough up blood.",
                    style = MaterialTheme.typography.bodyMedium)
            }
        } else {
            Text("See a doctor if you have pain, trouble breathing or swallowing, cough up blood, or stay hoarse for more than ${SickDay.HOARSENESS_WEEKS} weeks.",
                style = MaterialTheme.typography.bodySmall, color = muted)
        }
        Button(onClick = { model.checkingRecovery = true }) { Text("I feel better: check my voice") }
        TextButton(onClick = { prefs.endSickDays() }) { Text("Turn off without a check") }
    }
}

/** "Is your voice under the weather?" after a session (S20). Only asks. */
@Composable
fun SickPromptDialog(model: VoiceModel) {
    val session = model.sickPromptSession ?: return
    if (model.alert != null || model.noisySession != null) return
    AlertDialog(
        onDismissRequest = { model.sickPromptSession = null },
        title = { Text("Is your voice under the weather?") },
        text = { Text("Your voice sounded less clear and steady than your baseline for this whole session. If you have a cold, a sore throat or a blocked nose, sick day mode switches to gentle exercises and keeps these days out of your trends. Only you can tell: this is a guess from the mic, not a diagnosis.") },
        confirmButton = { TextButton(onClick = { model.acceptSickPrompt(session) }) { Text("Turn on sick day mode") } },
        dismissButton = { TextButton(onClick = { model.sickPromptSession = null }) { Text("No, I'm fine") } },
    )
}

/** Port of iOS `RecoveryCheckView`: back-to-baseline check, shown over the tabs. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun RecoveryCheckScreen(model: VoiceModel, requestMic: (() -> Unit) -> Unit, onClose: () -> Unit) {
    val prefs = model.prefs
    val pitch by model.audio.pitch.collectAsState()
    val quality by model.audio.quality.collectAsState()
    val listening by model.audio.isListening.collectAsState()
    val noisy by model.audio.isNoisy.collectAsState()
    val steps = SickDay.checkSteps

    var step by remember { mutableIntStateOf(0) }
    var stepElapsed by remember { mutableDoubleStateOf(0.0) }
    var finished by remember { mutableStateOf(false) }
    var startedCapture by remember { mutableStateOf(false) }
    val pitchSamples = remember { mutableListOf<Double>() }
    val qualitySamples = remember { mutableListOf<VoiceQuality>() }

    val currentPitch by rememberUpdatedState(pitch)
    val currentQuality by rememberUpdatedState(quality)
    val currentNoisy by rememberUpdatedState(noisy)
    val running by rememberUpdatedState(listening && !finished)
    LaunchedEffect(finished) {
        while (!finished) {
            delay((CHECK_TICK * 1000).toLong())
            if (!running) continue
            currentPitch?.let { p ->
                pitchSamples += p.frequency
                // Noise lowers clarity, so noisy moments are left out of it.
                if (!currentNoisy) currentQuality?.let { qualitySamples += it }
            }
            stepElapsed += CHECK_TICK
            if (stepElapsed >= steps[minOf(step, steps.lastIndex)].seconds) {
                stepElapsed = 0.0
                if (step + 1 < steps.size) step++ else {
                    finished = true
                    if (startedCapture) { startedCapture = false; model.setListening(false) }
                }
            }
        }
    }
    DisposableEffect(Unit) { onDispose { if (startedCapture) model.setListening(false) } }
    BackHandler { onClose() }

    Scaffold(
        topBar = { TopAppBar(title = { Text("Voice check") }, navigationIcon = {
            IconButton(onClick = onClose) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Close") }
        }) },
        bottomBar = {
            if (!finished) Surface(tonalElevation = 3.dp) {
                Button(onClick = {
                    if (listening) model.setListening(false)
                    else requestMic { model.setListening(true); startedCapture = true }
                }, Modifier.fillMaxWidth().padding(16.dp).height(52.dp)) {
                    Icon(if (listening) Icons.Filled.Pause else Icons.Outlined.Mic, null)
                    Text(if (listening) "  Pause" else "  Start")
                }
            }
        },
    ) { padding ->
        Column(Modifier.padding(padding).fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)) {
            val muted = MaterialTheme.colorScheme.onSurfaceVariant
            if (!finished) {
                val current = steps[minOf(step, steps.lastIndex)]
                Text("About a minute. It compares today's range with your usual practice range from before you were unwell, and your clarity with your baseline.",
                    style = MaterialTheme.typography.bodyMedium, color = muted)
                Text(pitch?.note?.name ?: "–", fontSize = 48.sp, fontWeight = FontWeight.SemiBold,
                    color = if (pitch == null) muted.copy(alpha = 0.5f) else MaterialTheme.colorScheme.onSurface)
                Text("Step ${minOf(step, steps.lastIndex) + 1} of ${steps.size}", color = muted)
                Text(rs(current.text), style = MaterialTheme.typography.titleLarge)
                LinearProgressIndicator(progress = { minOf(stepElapsed / current.seconds, 1.0).toFloat() }, Modifier.fillMaxWidth())
                if (noisy && listening) NoiseBanner()
            } else {
                val since = Instant.ofEpochMilli((prefs.sickSince * 1000).toLong())
                val report = SickDay.recovery(pitchSamples, CHECK_TICK, QualitySummary.of(qualitySamples),
                    model.store.data.baseline?.quality, SickDay.usualRange(model.store.data.sessions, since))
                if (report != null) {
                    Text(if (report.looksBack) "Your voice looks ready" else "Not quite back yet",
                        style = MaterialTheme.typography.headlineSmall, color = if (report.looksBack) Green else Accent)
                    SickDay.summary(report).forEach { Text(it) }
                    Text("Only you know how your throat feels. These readings are a guide, not a diagnosis.",
                        style = MaterialTheme.typography.bodySmall, color = muted)
                    Button(onClick = { prefs.endSickDays(); onClose() }, Modifier.fillMaxWidth()) { Text("Back to my usual plan") }
                    OutlinedButton(onClick = onClose, Modifier.fillMaxWidth()) { Text("Stay in sick day mode") }
                } else {
                    Text("The mic heard too little voice to compare. Tap Start and hum or slide aloud.")
                    Button(onClick = {
                        step = 0; stepElapsed = 0.0; pitchSamples.clear(); qualitySamples.clear(); finished = false
                    }) { Text("Try again") }
                }
            }
        }
    }
}
