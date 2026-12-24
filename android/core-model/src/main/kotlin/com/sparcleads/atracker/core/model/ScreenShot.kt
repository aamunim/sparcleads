package com.sparcleads.atracker.core.model

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/**
 * Three fingers put down and lifted together: a picture of the screen for support (§8.3, D381).
 * Fed with every touch of the window; tells what to do with it.
 */
class ThreeFingerTap(private val slop: Float) {
    enum class Kind { Down, MoreDown, Move, LessDown, Up, Cancel }

    enum class Step {
        /** Not ours: the page gets it. */
        Pass,

        /** The third finger came: the page must forget the touch it has seen so far. */
        TakeOver,

        /** Ours, nothing to do yet. */
        Swallow,

        /** All fingers are up: take the picture. */
        Tap
    }

    private var start = 0L
    private var first = emptyList<Pair<Float, Float>>()
    private var ours = false
    private var good = false

    fun step(kind: Kind, time: Long, points: List<Pair<Float, Float>>): Step {
        when (kind) {
            Kind.Down -> {
                start = time
                ours = false
                good = false
            }
            Kind.MoreDown -> if (points.size == 3 && !ours && time - start <= TOGETHER_MS) {
                ours = true
                good = true
                first = points
                return Step.TakeOver
            } else {
                good = false
            }
            Kind.Move -> if (good && points.size == first.size &&
                points.zip(first).any { (a, b) -> abs(a.first - b.first) > slop || abs(a.second - b.second) > slop }
            ) {
                good = false
            }
            Kind.LessDown -> Unit
            Kind.Up, Kind.Cancel -> {
                val tap = ours && good && kind == Kind.Up && time - start <= TAP_MS
                val mine = ours
                ours = false
                good = false
                return if (tap) {
                    Step.Tap
                } else if (mine) {
                    Step.Swallow
                } else {
                    Step.Pass
                }
            }
        }
        return if (ours) Step.Swallow else Step.Pass
    }

    companion object {
        const val TOGETHER_MS = 300L
        const val TAP_MS = 700L
    }
}

/** A part of a picture in its own pixels. */
data class ShotArea(val left: Int, val top: Int, val width: Int, val height: Int) {
    companion object {
        /** What was drawn from one corner to the other on a [viewW] × [viewH] view of the picture; null when too small to be meant. */
        fun of(from: Pair<Float, Float>, to: Pair<Float, Float>, viewW: Int, viewH: Int, imageW: Int, imageH: Int): ShotArea? {
            if (viewW <= 0 || viewH <= 0) return null
            fun x(v: Float) = (v / viewW * imageW).toInt().coerceIn(0, imageW)
            fun y(v: Float) = (v / viewH * imageH).toInt().coerceIn(0, imageH)
            val l = x(min(from.first, to.first))
            val t = y(min(from.second, to.second))
            val w = x(max(from.first, to.first)) - l
            val h = y(max(from.second, to.second)) - t
            return if (w < MIN || h < MIN) null else ShotArea(l, t, w, h)
        }

        private const val MIN = 12
    }
}
