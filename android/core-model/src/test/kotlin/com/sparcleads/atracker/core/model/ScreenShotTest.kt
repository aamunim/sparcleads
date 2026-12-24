package com.sparcleads.atracker.core.model

import com.sparcleads.atracker.core.model.ThreeFingerTap.Kind
import com.sparcleads.atracker.core.model.ThreeFingerTap.Step
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ScreenShotTest {
    private fun at(vararg x: Int) = x.map { it.toFloat() to 100f }

    private fun ThreeFingerTap.three(third: Long = 80): Step {
        step(Kind.Down, 0, at(10))
        step(Kind.MoreDown, 40, at(10, 200))
        return step(Kind.MoreDown, third, at(10, 200, 400))
    }

    @Test
    fun threeFingersTogetherAreATap() {
        val t = ThreeFingerTap(20f)
        assertEquals(Step.Pass, t.step(Kind.Down, 0, at(10)))
        assertEquals(Step.Pass, t.step(Kind.MoreDown, 40, at(10, 200)))
        assertEquals(Step.TakeOver, t.step(Kind.MoreDown, 80, at(10, 200, 400)))
        assertEquals(Step.Swallow, t.step(Kind.Move, 100, at(14, 205, 396)))
        assertEquals(Step.Swallow, t.step(Kind.LessDown, 200, at(10, 200, 400)))
        assertEquals(Step.Tap, t.step(Kind.Up, 240, at(10)))
        // the next touch belongs to the page again
        assertEquals(Step.Pass, t.step(Kind.Down, 900, at(10)))
        assertEquals(Step.Pass, t.step(Kind.Up, 950, at(10)))
    }

    @Test
    fun aSwipeALongHoldAndAFourthFingerAreNot() {
        val t = ThreeFingerTap(20f)
        t.three()
        t.step(Kind.Move, 120, at(10, 200, 460))
        assertEquals(Step.Swallow, t.step(Kind.Up, 300, at(10)))
        t.three()
        assertEquals(Step.Swallow, t.step(Kind.Up, 1_200, at(10)))
        t.three()
        t.step(Kind.MoreDown, 120, at(10, 200, 400, 500))
        assertEquals(Step.Swallow, t.step(Kind.Up, 300, at(10)))
        t.three()
        assertEquals(Step.Swallow, t.step(Kind.Cancel, 300, at(10)))
        // the third finger came late: a pinch goes on as it was
        assertEquals(Step.Pass, t.three(third = 900))
        assertEquals(Step.Pass, t.step(Kind.Up, 1_000, at(10)))
    }

    @Test
    fun aDrawnBoxInThePicturesOwnPixels() {
        assertEquals(ShotArea(100, 200, 300, 400), ShotArea.of(200f to 300f, 50f to 100f, 360, 800, 720, 1600))
        // over the edge: only what is on the picture
        assertEquals(ShotArea(0, 0, 720, 200), ShotArea.of(-40f to -5f, 900f to 100f, 360, 800, 720, 1600))
        assertNull(ShotArea.of(50f to 50f, 52f to 90f, 360, 800, 720, 1600))
        assertNull(ShotArea.of(0f to 0f, 10f to 10f, 0, 0, 720, 1600))
    }
}
