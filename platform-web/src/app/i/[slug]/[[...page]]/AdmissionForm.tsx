"use client";

import { useEffect, useState } from "react";
import { usePageLang, useSay } from "@/components/PageLang";
import { nameIn } from "@/lib/pageLang";
import { SELF_TOKEN } from "@/lib/selfService";
import {
  ANY_TIME,
  bdMobile,
  CALL_TIMES,
  choiceName,
  collegeName,
  customValues,
  EDUCATION,
  errorText,
  fieldGroups,
  fieldRule,
  missingCustom,
  rpcHeaders,
  rpcUrl,
  validate,
  type CustomRaw,
  coursesIn,
  type FormFields,
  type FormInfo,
  type PublicField,
} from "@/lib/publicForm";

type Props = { slug: string; info: FormInfo; refCode: string | null };

async function rpc(
  name: string,
  body: unknown,
): Promise<Record<string, unknown> | null> {
  const url = rpcUrl(name);
  if (!url) return null;
  try {
    const res = await fetch(url, {
      method: "POST",
      headers: rpcHeaders(),
      body: JSON.stringify(body),
    });
    if (!res.ok) return null;
    const text = await res.text();
    return text ? (JSON.parse(text) as Record<string, unknown>) : {};
  } catch {
    return null;
  }
}

function initials(name: string): string {
  return name
    .split(/\s+/)
    .filter(Boolean)
    .slice(0, 2)
    .map((w) => w[0])
    .join("")
    .toUpperCase();
}

const box: React.CSSProperties = {
  display: "block",
  width: "100%",
  padding: 10,
  fontSize: 16,
  boxSizing: "border-box",
};

function Chips({
  options,
  names,
  value,
  onPick,
}: {
  options: readonly string[];
  /** What to show for a value; the value itself is what is sent. */
  names: (v: string) => string;
  value: string;
  onPick: (v: string) => void;
}) {
  return (
    <div style={{ display: "flex", flexWrap: "wrap", gap: 6 }}>
      {options.map((o) => (
        <button
          key={o}
          type="button"
          onClick={() => onPick(value === o ? "" : o)}
          aria-pressed={value === o}
          style={{
            padding: "6px 12px",
            borderRadius: 16,
            border: "1px solid #888",
            background: value === o ? "#1f6f4a" : "transparent",
            color: value === o ? "#fff" : "inherit",
          }}
        >
          {names(o)}
        </button>
      ))}
    </div>
  );
}

const chip = (on: boolean): React.CSSProperties => ({
  padding: "6px 12px",
  borderRadius: 16,
  border: "1px solid #888",
  background: on ? "#1f6f4a" : "transparent",
  color: on ? "#fff" : "inherit",
});

/** One of the institution's own fields (D230), drawn by its type. */
export function CustomInput({
  f,
  value,
  onChange,
}: {
  f: PublicField;
  value: CustomRaw[string];
  onChange: (v: CustomRaw[string]) => void;
}) {
  const w = useSay();
  const english = usePageLang() === "en";
  const label = ((english && f.label_en) || f.label_bn) + (f.required ? " *" : "");
  const help = f.help_bn ? (
    <span style={{ opacity: 0.75, fontSize: 14 }}>{f.help_bn}</span>
  ) : null;
  const options = f.options ?? [];
  const optionName = (o: { key: string; label_bn?: string; label_en?: string }) =>
    (english && o.label_en) || o.label_bn || o.key;
  if (f.type === "yes_no") {
    return (
      <div>
        {label}
        <div style={{ display: "flex", gap: 6 }}>
          {[
            [true, w("হ্যাঁ", "Yes")],
            [false, w("না", "No")],
          ].map(([v, t]) => (
            <button
              key={String(v)}
              type="button"
              aria-pressed={value === v}
              onClick={() => onChange(value === v ? undefined : (v as boolean))}
              style={chip(value === v)}
            >
              {t as string}
            </button>
          ))}
        </div>
        {help}
      </div>
    );
  }
  if (f.type === "multi_select" || f.type === "rating") {
    const list =
      f.type === "rating"
        ? ["1", "2", "3", "4", "5"].map((k) => ({
            key: k,
            label_bn: "★".repeat(Number(k)),
          }))
        : options;
    const picked = Array.isArray(value)
      ? value
      : typeof value === "string" && value
        ? [value]
        : [];
    const toggle = (k: string) => {
      if (f.type === "rating") return onChange(picked[0] === k ? "" : k);
      onChange(
        picked.includes(k) ? picked.filter((x) => x !== k) : [...picked, k],
      );
    };
    return (
      <div>
        {label}
        <div style={{ display: "flex", flexWrap: "wrap", gap: 6 }}>
          {list.map((o) => (
            <button
              key={o.key}
              type="button"
              aria-pressed={picked.includes(o.key)}
              onClick={() => toggle(o.key)}
              style={chip(picked.includes(o.key))}
            >
              {optionName(o)}
            </button>
          ))}
        </div>
        {help}
      </div>
    );
  }
  const text = typeof value === "string" ? value : "";
  return (
    <label>
      {label}
      {f.type === "dropdown" ? (
        <select
          style={box}
          value={text}
          onChange={(e) => onChange(e.target.value)}
        >
          <option value="">{w("বেছে নিন", "Choose")}</option>
          {options.map((o) => (
            <option key={o.key} value={o.key}>
              {optionName(o)}
            </option>
          ))}
        </select>
      ) : f.type === "long_text" ? (
        <textarea
          style={box}
          rows={3}
          maxLength={2000}
          value={text}
          onChange={(e) => onChange(e.target.value)}
        />
      ) : (
        <input
          style={box}
          type={
            f.type === "date"
              ? "date"
              : f.type === "email"
                ? "email"
                : f.type === "url"
                  ? "url"
                  : "text"
          }
          inputMode={
            ["integer", "decimal", "currency"].includes(f.type)
              ? "decimal"
              : f.type === "phone"
                ? "tel"
                : undefined
          }
          maxLength={500}
          value={text}
          onChange={(e) => onChange(e.target.value)}
        />
      )}
      {help}
    </label>
  );
}

// The light Bangla admission page (spec §6.3 14.3): who invited you, three steps, the form, thanks.
export default function AdmissionForm({ slug, info, refCode }: Props) {
  const w = useSay();
  const lang = usePageLang();
  const choice = (v: string) => choiceName(v, lang);
  const say = (e: string | null | undefined) => errorText(e, lang);
  const courses = info.courses ?? [];
  const [f, setF] = useState<FormFields>({
    name: "",
    phone: "",
    course_id: courses.length === 1 ? courses[0].id : "",
    branch_id: "",
    education: "",
    call_time: "",
    area: "",
    note: "",
  });
  const custom = info.custom_fields ?? [];
  const [cv, setCv] = useState<CustomRaw>({});
  const texts = info.layout?.texts ?? {};
  // the institution's own texts; the other language when only that one was written
  const own = (bn?: string, en?: string) => (lang === "en" ? en || bn : bn || en);
  const intro = own(texts.intro_bn, texts.intro_en);
  const thanks = own(texts.thanks_bn, texts.thanks_en);
  const timed = f.call_time !== "" && f.call_time !== ANY_TIME;
  const shown = (k: string) => fieldRule(info, k) !== "hidden";
  const star = (k: string) => (fieldRule(info, k) === "required" ? " *" : "");
  const [trap, setTrap] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [phoneHint, setPhoneHint] = useState(false);
  const [busy, setBusy] = useState(false);
  const [done, setDone] = useState(false);
  // "Continue your application" (D333): the page asks for a code before it shows anything
  const [next, setNext] = useState<string | null>(null);
  const finish = (out: Record<string, unknown>) => {
    if (typeof out.continue === "string" && SELF_TOKEN.test(out.continue)) setNext(out.continue);
    setDone(true);
  };
  const [verify, setVerify] = useState<{ id: string; masked: string } | null>(
    null,
  );
  const [code, setCode] = useState("");
  // seconds until a new code may be asked for (D256)
  const [resendIn, setResendIn] = useState(0);
  useEffect(() => {
    if (resendIn <= 0) return;
    const t = setTimeout(() => setResendIn((n) => n - 1), 1000);
    return () => clearTimeout(t);
  }, [resendIn]);
  const college = collegeName(info, lang);
  const inviter = info.inviter;

  // one open per browser visit
  useEffect(() => {
    if (!refCode) return;
    const key = `refer-open:${refCode.toUpperCase()}`;
    try {
      if (sessionStorage.getItem(key)) return;
      sessionStorage.setItem(key, "1");
    } catch {
      // private windows still count
    }
    void rpc("public_refer_open", { p_slug: slug, p_code: refCode });
  }, [slug, refCode]);

  const set = (k: keyof FormFields) => (v: string) =>
    setF((o) => ({ ...o, [k]: v }));
  // two or more branches (D290): a branch narrows the classes, a class of one branch picks its branch
  const branches = info.branches ?? [];
  const shownCourses = coursesIn(info, f.branch_id);
  // an own field can show for a course or a branch (D384)
  const picked = { ...cv, course: f.course_id, branch: f.branch_id };
  const pickBranch = (b: string) =>
    setF((o) => {
      const keep = coursesIn(info, b).some((c) => c.id === o.course_id);
      return { ...o, branch_id: b, course_id: keep ? o.course_id : "" };
    });
  const pickCourse = (id: string) =>
    setF((o) => ({
      ...o,
      course_id: id,
      branch_id: courses.find((c) => c.id === id)?.branch_id ?? o.branch_id,
    }));

  async function send(e: React.FormEvent) {
    e.preventDefault();
    const bad = validate(f, info);
    if (bad) {
      setError(say(bad));
      return;
    }
    if (missingCustom(custom, picked)) return setError(say("required"));
    const values = customValues(custom, picked);
    if (!values) return setError(say("number"));
    setBusy(true);
    setError(null);
    const out = await rpc("public_submit", {
      p_form_token: info.form_token,
      p_fields: {
        ...f,
        branch_id: f.branch_id || undefined,
        phone: bdMobile(f.phone),
        ref: refCode ?? undefined,
        custom: Object.keys(values).length > 0 ? values : undefined,
      },
      p_honeypot: trap || null,
      p_device_hash: null,
    });
    setBusy(false);
    if (!out) return setError(say("network"));
    if (out.ok !== true) return setError(say(out.error as string));
    if (out.need_code) {
      setResendIn(60);
      return setVerify({
        id: out.verification_id as string,
        masked: out.masked as string,
      });
    }
    finish(out);
  }

  async function sendCode(e: React.FormEvent) {
    e.preventDefault();
    if (!verify) return;
    setBusy(true);
    const out = await rpc("public_verify_code", {
      p_verification_id: verify.id,
      p_code: code.trim(),
    });
    setBusy(false);
    if (!out) return setError(say("network"));
    if (out.ok !== true) return setError(say("wrong_code"));
    finish(out);
  }

  async function resendCode() {
    if (!verify) return;
    setBusy(true);
    setError(null);
    const out = await rpc("public_resend_code", {
      p_verification_id: verify.id,
    });
    setBusy(false);
    if (!out) return setError(say("network"));
    if (out.ok !== true) {
      if (out.error === "wait") setResendIn(Number(out.seconds) || 60);
      return setError(say(out.error as string));
    }
    setCode("");
    setResendIn(60);
  }

  if (done) {
    return (
      <section lang={lang}>
        <h2>{w("ধন্যবাদ! আপনার তথ্য আমরা পেয়েছি।", "Thank you! We have your details.")}</h2>
        {thanks ? (
          <p style={{ whiteSpace: "pre-line" }}>{thanks}</p>
        ) : (
          <p>
            {w(
              `${college}-এর একজন প্রতিনিধি ${timed ? `${f.call_time}য়` : "শীঘ্রই"} আপনাকে কল করবেন।`,
              `Somebody from ${college} will call you ${timed ? `in the ${choice(f.call_time).toLowerCase()}` : "soon"}.`,
            )}
          </p>
        )}
        {next && (
          <section>
            <p>
              <a
                href={`/a/${next}`}
                rel="noreferrer"
                style={{
                  display: "inline-block",
                  padding: "10px 16px",
                  borderRadius: 8,
                  background: "#1f6f4a",
                  color: "#fff",
                  textDecoration: "none",
                }}
              >
                {w("আবেদন চালিয়ে যান ›", "Continue your application ›")}
              </a>
            </p>
            <p>
              {w("মোবাইলে আসা কোড দিয়ে ফর্ম পূরণ, কাগজ পাঠানো আর আবেদনের অবস্থা দেখতে পারবেন। এখনই বা পরে; পাতাটি সেভ করে রাখুন।", "With a code sent to your mobile you can fill in the form, send papers and see how your application goes. Now or later; save the page.")}
            </p>
          </section>
        )}
        {info.phone && (
          <p>
            <a href={`tel:${info.phone}`}>
              {w("📞 এখনই কলেজে কল করুন", "📞 Call us now")} ({info.phone})
            </a>
          </p>
        )}
        {info.address && <p>📍 {info.address}</p>}
      </section>
    );
  }

  return (
    <section lang={lang} style={{ maxWidth: 480 }}>
      {inviter?.name && (
        <div
          style={{
            display: "flex",
            gap: 12,
            alignItems: "center",
            margin: "12px 0",
          }}
        >
          <span
            aria-hidden
            style={{
              width: 44,
              height: 44,
              borderRadius: 22,
              background: "#1f6f4a",
              color: "#fff",
              display: "grid",
              placeItems: "center",
              fontWeight: 700,
            }}
          >
            {initials(inviter.name)}
          </span>
          <div>
            <strong>
              {w(
                `${inviter.name} আপনাকে ${college}-তে আমন্ত্রণ জানিয়েছেন`,
                `${inviter.name} invites you to ${college}`,
              )}
            </strong>
            {inviter.info && (
              <div style={{ opacity: 0.75 }}>{inviter.info}</div>
            )}
          </div>
        </div>
      )}
      <ol>
        <li>{w("নিচের ফর্মটি পূরণ করুন", "Fill in the form below")}</li>
        <li>{w("আমাদের প্রতিনিধি আপনাকে কল করবেন", "We call you")}</li>
        <li>{w("কলেজে এসে ভর্তি নিশ্চিত করুন", "Come and confirm your admission")}</li>
      </ol>
      {error && (
        <p role="alert" style={{ color: "#b42318" }}>
          {error}
        </p>
      )}
      {verify ? (
        <form onSubmit={sendCode}>
          <p>
            {w(
              `${verify.masked} নম্বরে একটি ৬ অঙ্কের কোড পাঠানো হয়েছে।`,
              `We sent a 6-digit code to ${verify.masked}.`,
            )}
          </p>
          <input
            style={box}
            inputMode="numeric"
            maxLength={6}
            value={code}
            onChange={(e) => setCode(e.target.value)}
            aria-label={w("কোড", "Code")}
          />
          <button
            type="submit"
            disabled={busy}
            style={{ ...box, marginTop: 12 }}
          >
            {w("নিশ্চিত করুন", "Confirm")}
          </button>
          <button
            type="button"
            onClick={resendCode}
            disabled={busy || resendIn > 0}
            style={{
              marginTop: 8,
              background: "none",
              border: "none",
              color: resendIn > 0 ? "#888" : "#1d4ed8",
              cursor: resendIn > 0 ? "default" : "pointer",
            }}
          >
            {resendIn > 0
              ? w(
                  `নতুন কোড চাইতে পারবেন ${resendIn} সেকেন্ড পরে`,
                  `You can ask for a new code in ${resendIn} seconds`,
                )
              : w("কোড পাননি? নতুন কোড পাঠান", "No code? Send a new one")}
          </button>
        </form>
      ) : (
        <form onSubmit={send} style={{ display: "grid", gap: 12 }}>
          {intro && (
            <p
              style={{
                margin: 0,
                padding: "8px 12px",
                borderRadius: 8,
                background: "#fff6e0",
                whiteSpace: "pre-line",
              }}
            >
              {intro}
            </p>
          )}
          <label>
            {w("পুরো নাম *", "Full name *")}
            <input
              style={box}
              value={f.name}
              maxLength={80}
              onChange={(e) => set("name")(e.target.value)}
            />
          </label>
          <label>
            {w("মোবাইল নম্বর *", "Mobile number *")}
            <input
              style={box}
              inputMode="tel"
              placeholder="01XXXXXXXXX"
              value={f.phone}
              onChange={(e) => set("phone")(e.target.value)}
              onBlur={() => setPhoneHint(f.phone !== "" && !bdMobile(f.phone))}
            />
            {phoneHint && (
              <span style={{ color: "#b42318" }}>{say("phone")}</span>
            )}
          </label>
          {branches.length > 1 && shown("branch") && (
            <label>
              {w("শাখা", "Branch")}{star("branch")}
              <select
                style={box}
                value={f.branch_id}
                onChange={(e) => pickBranch(e.target.value)}
              >
                <option value="">{w("সব শাখা", "All branches")}</option>
                {branches.map((b) => (
                  <option key={b.id} value={b.id}>
                    {b.name}
                  </option>
                ))}
              </select>
            </label>
          )}
          {courses.length > 0 && shown("course") && (
            <label>
              {w("কোর্স", "Course")}{star("course")}
              <select
                style={box}
                value={f.course_id}
                onChange={(e) => pickCourse(e.target.value)}
              >
                {shownCourses.length > 1 && <option value="">{w("বেছে নিন", "Choose")}</option>}
                {shownCourses.map((c) => (
                  <option key={c.id} value={c.id}>
                    {nameIn(lang, c)}
                  </option>
                ))}
              </select>
            </label>
          )}
          {shown("education") && (
            <div>
              {w("বর্তমান শিক্ষা", "Education now")}{star("education")}
              <Chips
                options={EDUCATION}
                names={choice}
                value={f.education}
                onPick={set("education")}
              />
            </div>
          )}
          {shown("call_time") && (
            <div>
              {w("কখন কল করলে সুবিধা", "Best time to call")}{star("call_time")}
              <Chips
                options={CALL_TIMES}
                names={choice}
                value={f.call_time}
                onPick={set("call_time")}
              />
            </div>
          )}
          {fieldGroups(custom, picked, lang === "en").map(([title, group], gi) => (
            <div key={gi} style={{ display: "contents" }}>
              {title && (
                <h3 style={{ margin: "12px 0 0", fontSize: 16 }}>{title}</h3>
              )}
              {group.map((cf) => (
                <CustomInput
                  key={cf.key}
                  f={cf}
                  value={cv[cf.key]}
                  onChange={(v) => setCv((o) => ({ ...o, [cf.key]: v }))}
                />
              ))}
            </div>
          ))}
          {shown("area") && (
            <label>
              {w("এলাকা", "Area")}{star("area")}
              <input
                style={box}
                placeholder={w("যেমন: মিরপুর, ঢাকা", "For example: Mirpur, Dhaka")}
                maxLength={80}
                value={f.area}
                onChange={(e) => set("area")(e.target.value)}
              />
            </label>
          )}
          {shown("note") && (
            <label>
              {w("প্রশ্ন বা নোট", "Question or note")}{star("note")}
              <textarea
                style={box}
                rows={3}
                maxLength={500}
                value={f.note}
                onChange={(e) => set("note")(e.target.value)}
              />
            </label>
          )}
          <input
            tabIndex={-1}
            autoComplete="off"
            aria-hidden
            value={trap}
            onChange={(e) => setTrap(e.target.value)}
            style={{ position: "absolute", left: -9999, width: 1, height: 1 }}
            name="website"
          />
          <button
            type="submit"
            disabled={busy}
            style={{ ...box, background: "#1f6f4a", color: "#fff", border: 0 }}
          >
            {busy ? w("পাঠানো হচ্ছে…", "Sending…") : w("পাঠান", "Send")}
          </button>
        </form>
      )}
    </section>
  );
}
