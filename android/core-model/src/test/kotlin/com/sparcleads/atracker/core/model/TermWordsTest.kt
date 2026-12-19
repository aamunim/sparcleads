package com.sparcleads.atracker.core.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class TermWordsTest {
    private fun t(en: String, pl: String?, bn: String, over: Boolean = true) = TermValue(en, pl, bn, over)

    private val r = TermWords.replacer(
        mapOf(
            "term.lead" to t("Student", "Students", "ছাত্র"),
            "term.student" to t("Learner", "Learners", "শিক্ষার্থী"),
            "term.roll" to t("ID", "IDs", "আইডি"),
            "term.course" to t("Course", "Courses", "কোর্স", over = false)
        )
    )!!

    @Test
    fun englishKeepsCaseAndPlural() {
        assertEquals("Add student", r.apply("Add lead"))
        assertEquals("STUDENTS today", r.apply("LEADS today"))
        assertEquals("3 Students, no Learner yet", r.apply("3 Leads, no Student yet")) // one pass, never twice
        assertEquals("Leadership", r.apply("Leadership"))
        assertEquals("Team lead", r.apply("Team lead"))
    }

    @Test
    fun banglaKeepsSuffixAndWordStart() {
        assertEquals("নতুন ছাত্রের তালিকা", r.apply("নতুন লিডের তালিকা"))
        assertEquals("টিম লিডার", r.apply("টিম লিডার"))
        assertEquals("কন্ট্রোল প্যানেল", r.apply("কন্ট্রোল প্যানেল")) // রোল inside a word stays
        assertEquals("আইডি নম্বর", r.apply("রোল নম্বর"))
    }

    @Test
    fun nothingRenamed() {
        assertNull(TermWords.replacer(mapOf("term.lead" to t("Lead", "Leads", "লিড"))))
        assertNull(TermWords.replacer(mapOf("term.lead" to t("Student", "Students", "ছাত্র", over = false))))
    }
}
