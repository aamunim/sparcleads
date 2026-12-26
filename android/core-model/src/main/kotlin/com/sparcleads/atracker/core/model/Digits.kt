package com.sparcleads.atracker.core.model

import com.sparcleads.atracker.shared.BdMobile

/** What somebody types into a number box, with ০–৯ as 0–9: a Bangla keyboard writes them, and Kotlin reads no amount from them. */
fun String.latinDigits(): String = BdMobile.toAsciiDigits(this)
