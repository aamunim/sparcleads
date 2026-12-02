package com.sparcleads.atracker.shared

/**
 * Formula fields (spec §1.12; grammar and functions decided in D42). One engine for the app's
 * editor (check, live preview) and, through the shared vectors, for the server's evaluator.
 *
 * Grammar, lowest precedence first:
 *   or      := and ("or" and)*
 *   and     := not ("and" not)*
 *   not     := "not" not | compare
 *   compare := add (("=" | "!=" | "<" | "<=" | ">" | ">=") add)?
 *   add     := mul (("+" | "-") mul)*
 *   mul     := unary (("*" | "/") unary)*
 *   unary   := "-" unary | primary
 *   primary := number | 'text' | true | false | null | name "(" args ")" | name | "(" or ")"
 *
 * Empty (null) inputs make the result empty, except inside coalesce / if / concat. Dividing by
 * zero gives empty.
 */
object Formula {
    enum class Type { NUMBER, TEXT, BOOL, DATE, EMPTY }

    /** A day as days since 1970-01-01 (no time, no zone). */
    data class Day(val epochDay: Long) : Comparable<Day> {
        override fun compareTo(other: Day) = epochDay.compareTo(other.epochDay)
        override fun toString(): String = iso(epochDay)
    }

    class FormulaError(message: String) : Exception(message)

    const val MAX_LENGTH = 1000

    sealed interface Node
    private data class Num(val v: Double) : Node
    private data class Str(val v: String) : Node
    private data class DateLit(val v: Day) : Node
    private data class Bool(val v: Boolean) : Node
    private data object Null : Node
    private data class Ref(val key: String) : Node
    private data class Call(val name: String, val args: List<Node>) : Node
    private data class Unary(val op: String, val e: Node) : Node
    private data class Binary(val op: String, val a: Node, val b: Node) : Node

    // ------------------------------------------------------------------ parsing

    private data class Token(val kind: String, val text: String)

    private fun tokens(src: String): List<Token> {
        val out = mutableListOf<Token>()
        var i = 0
        while (i < src.length) {
            val c = src[i]
            when {
                c.isWhitespace() -> i++
                c.isDigit() || (c == '.' && i + 1 < src.length && src[i + 1].isDigit()) -> {
                    val start = i
                    while (i < src.length && (src[i].isDigit() || src[i] == '.')) i++
                    out += Token("num", src.substring(start, i))
                }
                c == '\'' -> {
                    val sb = StringBuilder()
                    i++
                    while (true) {
                        if (i >= src.length) throw FormulaError("A text in quotes is not closed.")
                        if (src[i] == '\'') {
                            if (i + 1 < src.length && src[i + 1] == '\'') {
                                sb.append('\'')
                                i += 2
                                continue
                            }
                            i++
                            break
                        }
                        sb.append(src[i++])
                    }
                    out += Token("str", sb.toString())
                }
                c.isLetter() || c == '_' -> {
                    val start = i
                    while (i < src.length && (src[i].isLetterOrDigit() || src[i] == '_' || src[i] == '.')) i++
                    out += Token("name", src.substring(start, i).lowercase())
                }
                src.startsWith("<=", i) || src.startsWith(">=", i) || src.startsWith("!=", i) -> {
                    out += Token("op", src.substring(i, i + 2))
                    i += 2
                }
                c in "+-*/=<>(),'" -> {
                    out += Token("op", c.toString())
                    i++
                }
                else -> throw FormulaError("Unexpected character: $c")
            }
        }
        return out
    }

    private class Parser(val t: List<Token>) {
        var p = 0
        fun peek(text: String) = p < t.size && t[p].kind != "str" && t[p].text == text
        fun eat(text: String): Boolean = if (peek(text)) {
            p++
            true
        } else {
            false
        }
        fun expect(text: String) {
            if (!eat(text)) throw FormulaError("Expected '$text'.")
        }

        fun parse(): Node {
            val n = or()
            if (p != t.size) throw FormulaError("Unexpected '${t[p].text}'.")
            return n
        }

        fun or(): Node {
            var n = and()
            while (eat("or")) n = Binary("or", n, and())
            return n
        }

        fun and(): Node {
            var n = not()
            while (eat("and")) n = Binary("and", n, not())
            return n
        }

        fun not(): Node = if (eat("not")) Unary("not", not()) else compare()

        fun compare(): Node {
            val n = add()
            for (op in listOf("<=", ">=", "!=", "=", "<", ">")) if (eat(op)) return Binary(op, n, add())
            return n
        }

        fun add(): Node {
            var n = mul()
            while (true) {
                n = if (eat("+")) {
                    Binary("+", n, mul())
                } else if (eat("-")) {
                    Binary("-", n, mul())
                } else {
                    return n
                }
            }
        }

        fun mul(): Node {
            var n = unary()
            while (true) {
                n = if (eat("*")) {
                    Binary("*", n, unary())
                } else if (eat("/")) {
                    Binary("/", n, unary())
                } else {
                    return n
                }
            }
        }

        fun unary(): Node = if (eat("-")) Unary("-", unary()) else primary()

        fun primary(): Node {
            if (p >= t.size) throw FormulaError("The formula ends too early.")
            val tok = t[p++]
            return when (tok.kind) {
                "num" -> Num(tok.text.toDoubleOrNull() ?: throw FormulaError("Not a number: ${tok.text}"))
                "str" -> Str(tok.text)
                "name" -> when (tok.text) {
                    "true" -> Bool(true)
                    "false" -> Bool(false)
                    "null" -> Null
                    else -> if (eat("(")) {
                        val args = mutableListOf<Node>()
                        if (!eat(")")) {
                            do args += or() while (eat(","))
                            expect(")")
                        }
                        // a 'YYYY-MM-DD' text given to a date function is a date (§1.12: age_on(dob, '2027-01-01'))
                        val dated = if (tok.text in
                            DATE_FUNCTIONS
                        ) {
                            args.map { a -> if (a is Str && ISO.matches(a.v)) DateLit(day(a.v)) else a }
                        } else {
                            args
                        }
                        Call(tok.text, dated)
                    } else {
                        Ref(tok.text)
                    }
                }
                else -> if (tok.text == "(") {
                    val n = or()
                    expect(")")
                    n
                } else {
                    throw FormulaError("Unexpected '${tok.text}'.")
                }
            }
        }
    }

    fun parse(src: String): Node {
        if (src.length > MAX_LENGTH) throw FormulaError("A formula has at most $MAX_LENGTH characters.")
        if (src.isBlank()) throw FormulaError("Write a formula.")
        return Parser(tokens(src)).parse()
    }

    // ------------------------------------------------------------------ checking

    private val DATE_FUNCTIONS = setOf("age_on", "days_between")
    private val ISO = Regex("^\\d{4}-\\d{2}-\\d{2}$")

    private val FUNCTIONS = setOf("if", "coalesce", "concat", "upper", "lower", "round", "age_on", "days_between", "today")

    /** Fields the formula reads, by key. */
    fun dependencies(node: Node): Set<String> = when (node) {
        is Ref -> setOf(node.key)
        is Call -> node.args.flatMap { dependencies(it) }.toSet()
        is Unary -> dependencies(node.e)
        is Binary -> dependencies(node.a) + dependencies(node.b)
        else -> emptySet()
    }

    /** The result type, or a FormulaError with a message for the editor (§1.12). */
    fun check(node: Node, fields: Map<String, Type>): Type = when (node) {
        is Num -> Type.NUMBER
        is Str -> Type.TEXT
        is DateLit -> Type.DATE
        is Bool -> Type.BOOL
        Null -> Type.EMPTY
        is Ref -> fields[node.key] ?: throw FormulaError("Unknown field: ${node.key}")
        is Unary -> {
            val t = check(node.e, fields)
            if (node.op == "-") need(t, Type.NUMBER, "'-' needs a number") else need(t, Type.BOOL, "'not' needs yes/no")
        }
        is Binary -> {
            val a = check(node.a, fields)
            val b = check(node.b, fields)
            when (node.op) {
                "+", "-", "*", "/" -> {
                    need(a, Type.NUMBER, "'${node.op}' needs numbers")
                    need(b, Type.NUMBER, "'${node.op}' needs numbers")
                }
                "and", "or" -> {
                    need(a, Type.BOOL, "'${node.op}' needs yes/no")
                    need(b, Type.BOOL, "'${node.op}' needs yes/no")
                }
                else -> {
                    if (a != Type.EMPTY && b != Type.EMPTY && a != b) throw FormulaError("Cannot compare ${a.word()} with ${b.word()}.")
                    Type.BOOL
                }
            }
        }
        is Call -> checkCall(node, fields)
    }

    private fun checkCall(c: Call, fields: Map<String, Type>): Type {
        if (c.name !in FUNCTIONS) throw FormulaError("Unknown function: ${c.name}")
        val args = c.args.map { check(it, fields) }
        fun count(n: Int) {
            if (args.size != n) throw FormulaError("`${c.name}` needs $n value${if (n == 1) "" else "s"}.")
        }
        return when (c.name) {
            "today" -> {
                count(0)
                Type.DATE
            }
            "if" -> {
                count(3)
                need(args[0], Type.BOOL, "`if` needs a yes/no first")
                same(args[1], args[2], "`if` needs both answers of one kind")
            }
            "coalesce" -> {
                if (args.isEmpty()) throw FormulaError("`coalesce` needs at least one value.")
                args.reduce { a, b -> same(a, b, "`coalesce` needs values of one kind") }
            }
            "concat" -> Type.TEXT
            "upper", "lower" -> {
                count(1)
                need(args[0], Type.TEXT, "`${c.name}` needs a text")
                Type.TEXT
            }
            "round" -> {
                count(2)
                need(args[0], Type.NUMBER, "`round` needs a number")
                need(args[1], Type.NUMBER, "`round` needs a number of digits")
                Type.NUMBER
            }
            "age_on", "days_between" -> {
                count(2)
                if (args.any { it != Type.DATE && it != Type.EMPTY }) throw FormulaError("`${c.name}` needs two dates.")
                Type.NUMBER
            }
            else -> throw FormulaError("Unknown function: ${c.name}")
        }
    }

    private fun need(t: Type, want: Type, message: String): Type {
        if (t != want && t != Type.EMPTY) throw FormulaError("$message.")
        return want
    }

    private fun same(a: Type, b: Type, message: String): Type = when {
        a == Type.EMPTY -> b
        b == Type.EMPTY -> a
        a == b -> a
        else -> throw FormulaError("$message.")
    }

    private fun Type.word() = when (this) {
        Type.NUMBER -> "a number"
        Type.TEXT -> "a text"
        Type.BOOL -> "yes/no"
        Type.DATE -> "a date"
        Type.EMPTY -> "empty"
    }

    /** A formula field that reads itself through others is refused, naming the loop (§1.12). */
    fun findCycle(deps: Map<String, Set<String>>): List<String>? {
        val state = mutableMapOf<String, Int>() // 1 = visiting, 2 = done
        val path = ArrayDeque<String>()
        fun visit(k: String): List<String>? {
            when (state[k]) {
                1 -> return path.toList().dropWhile { it != k } + k
                2 -> return null
            }
            state[k] = 1
            path.addLast(k)
            for (d in deps[k].orEmpty()) if (d in deps) visit(d)?.let { return it }
            path.removeLast()
            state[k] = 2
            return null
        }
        for (k in deps.keys.sorted()) visit(k)?.let { return it }
        return null
    }

    // ------------------------------------------------------------------ evaluation

    /** Values: Double, String, Boolean, Day or null. */
    fun eval(node: Node, values: Map<String, Any?>, today: Day): Any? = when (node) {
        is Num -> node.v
        is Str -> node.v
        is DateLit -> node.v
        is Bool -> node.v
        Null -> null
        is Ref -> values[node.key]
        is Unary -> eval(node.e, values, today)?.let { v -> if (node.op == "-") -(v as Double) else !(v as Boolean) }
        is Binary -> binary(node, values, today)
        is Call -> call(node, values, today)
    }

    private fun binary(b: Binary, values: Map<String, Any?>, today: Day): Any? {
        val x = eval(b.a, values, today) ?: return null
        val y = eval(b.b, values, today) ?: return null
        return when (b.op) {
            "+" -> (x as Double) + (y as Double)
            "-" -> (x as Double) - (y as Double)
            "*" -> (x as Double) * (y as Double)
            "/" -> if ((y as Double) == 0.0) null else (x as Double) / y
            "and" -> (x as Boolean) && (y as Boolean)
            "or" -> (x as Boolean) || (y as Boolean)
            "=" -> x == y
            "!=" -> x != y
            else -> {
                @Suppress("UNCHECKED_CAST")
                val c = (x as Comparable<Any>).compareTo(y)
                when (b.op) {
                    "<" -> c < 0
                    "<=" -> c <= 0
                    ">" -> c > 0
                    else -> c >= 0
                }
            }
        }
    }

    private fun call(c: Call, values: Map<String, Any?>, today: Day): Any? {
        fun arg(i: Int) = eval(c.args[i], values, today)
        return when (c.name) {
            "today" -> today
            "if" -> when (arg(0)) {
                true -> arg(1)
                false -> arg(2)
                else -> null
            }
            "coalesce" -> c.args.indices.firstNotNullOfOrNull { arg(it) }
            "concat" -> c.args.indices.joinToString("") { i -> text(arg(i)) }
            "upper" -> (arg(0) as String?)?.uppercase()
            "lower" -> (arg(0) as String?)?.lowercase()
            "round" -> {
                val n = arg(0) as Double? ?: return null
                val d = (arg(1) as Double? ?: return null).toInt().coerceIn(0, 6)
                var f = 1.0
                repeat(d) { f *= 10 }
                kotlin.math.round(n * f) / f
            }
            "days_between" -> {
                val a = arg(0) as Day? ?: return null
                val b = arg(1) as Day? ?: return null
                (b.epochDay - a.epochDay).toDouble()
            }
            "age_on" -> {
                val birth = arg(0) as Day? ?: return null
                val on = arg(1) as Day? ?: return null
                val (by, bm, bd) = civil(birth.epochDay)
                val (oy, om, od) = civil(on.epochDay)
                var years = oy - by
                if (om < bm || (om == bm && od < bd)) years--
                years.toDouble()
            }
            else -> null
        }
    }

    private fun text(v: Any?): String = when (v) {
        null -> ""
        is Double -> if (v == kotlin.math.floor(v) && kotlin.math.abs(v) < 1e15) v.toLong().toString() else v.toString()
        is Boolean -> if (v) "yes" else "no"
        else -> v.toString()
    }

    // ------------------------------------------------------------------ dates (no platform library)

    /** 'YYYY-MM-DD' → Day; text dates in formulas, e.g. age_on(dob, '2027-01-01'), are compared as days. */
    fun day(iso: String): Day {
        val m = Regex("^(\\d{4})-(\\d{2})-(\\d{2})$").find(iso) ?: throw FormulaError("Write dates as YYYY-MM-DD.")
        val (y, mo, d) = m.destructured
        return Day(epochDay(y.toInt(), mo.toInt(), d.toInt()))
    }

    // Howard Hinnant's days-from-civil and civil-from-days
    private fun epochDay(y0: Int, m: Int, d: Int): Long {
        val y = if (m <= 2) y0 - 1 else y0
        val era = (if (y >= 0) y else y - 399) / 400
        val yoe = y - era * 400
        val doy = (153 * (m + (if (m > 2) -3 else 9)) + 2) / 5 + d - 1
        val doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146097L + doe - 719468
    }

    private fun civil(z0: Long): Triple<Int, Int, Int> {
        val z = z0 + 719468
        val era = (if (z >= 0) z else z - 146096) / 146097
        val doe = (z - era * 146097).toInt()
        val yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
        val doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        val mp = (5 * doy + 2) / 153
        val d = doy - (153 * mp + 2) / 5 + 1
        val m = mp + (if (mp < 10) 3 else -9)
        val y = (yoe + era * 400).toInt() + (if (m <= 2) 1 else 0)
        return Triple(y, m, d)
    }

    private fun iso(epochDay: Long): String {
        val (y, m, d) = civil(epochDay)
        return "${y.toString().padStart(4, '0')}-${m.toString().padStart(2, '0')}-${d.toString().padStart(2, '0')}"
    }
}
