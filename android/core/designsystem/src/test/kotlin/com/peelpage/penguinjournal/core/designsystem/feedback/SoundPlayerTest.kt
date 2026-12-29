package com.peelpage.penguinjournal.core.designsystem.feedback

import android.media.AudioAttributes
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class SoundPlayerTest {
    @Test
    fun sfxUsesGameAudioUsageSoVolumeTracksMediaStream() {
        assertEquals(AudioAttributes.USAGE_GAME, SoundPlayer.SFX_AUDIO_USAGE)
    }

    @Test
    fun effectiveSfxVolumesApplyMasterGainWithinGentleRange() {
        for (sfx in EditorSFX.entries) {
            val effective = SoundPlayer.effectiveSfxVolume(sfx)
            assertTrue("Expected $sfx volume >= 0.05, got $effective", effective >= 0.05f)
            assertTrue("Expected $sfx volume <= 0.35, got $effective", effective <= 0.35f)
            assertTrue("Expected $sfx volume attenuated below default", effective < sfx.defaultVolume)
        }
    }

    @Test
    fun effectiveSfxVolumeClampsOutOfRangeInputs() {
        assertEquals(0.05f, SoundPlayer.effectiveSfxVolume(0.0f), 0.0001f)
        assertEquals(1.0f, SoundPlayer.effectiveSfxVolume(10.0f), 0.0001f)
    }
}
