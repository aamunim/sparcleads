"use client";

import { useState } from "react";
import { usePageLang, useSay } from "@/components/PageLang";
import { nameIn } from "@/lib/pageLang";
import { choiceName, EDUCATION, errorText, rpcHeaders, rpcUrl } from "@/lib/publicForm";
import {
  eventPayload,
  validateEvent,
  type EventFields,
  type EventInfo,
} from "@/lib/eventForm";

type Props = { code: string; info: EventInfo };

const box: React.CSSProperties = {
  display: "block",
  width: "100%",
  padding: 10,
  fontSize: 16,
  boxSizing: "border-box",
};

const empty: EventFields = {
  name: "",
  phone: "",
  course_id: "",
  area: "",
  education: "",
};

export default function EventForm({ code, info }: Props) {
  const w = useSay();
  const lang = usePageLang();
  const say = (e: string | null | undefined) => errorText(e, lang);
  const courses = info.courses ?? [];
  const asked = info.fields ?? [];
  const [f, setF] = useState<EventFields>({
    ...empty,
    course_id: courses.length === 1 ? courses[0].id : "",
  });
  const [trap, setTrap] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [done, setDone] = useState(false);
  const set = (k: keyof EventFields) => (v: string) =>
    setF((o) => ({ ...o, [k]: v }));

  async function send(e: React.FormEvent) {
    e.preventDefault();
    const bad = validateEvent(f, info);
    if (bad) return setError(say(bad));
    const url = rpcUrl("public_event_register");
    if (!url) return setError(say("network"));
    setBusy(true);
    setError(null);
    try {
      const res = await fetch(url, {
        method: "POST",
        headers: rpcHeaders(),
        body: JSON.stringify({
          p_code: code,
          p: eventPayload(f, info),
          p_honeypot: trap || null,
        }),
      });
      const out = res.ok
        ? ((await res.json()) as { ok?: boolean; error?: string })
        : null;
      if (!out) setError(say("network"));
      else if (out.ok !== true) setError(say(out.error));
      else setDone(true);
    } catch {
      setError(say("network"));
    } finally {
      setBusy(false);
    }
  }

  if (done) {
    return (
      <section>
        <h2>{w("ধন্যবাদ! আপনার তথ্য আমরা পেয়েছি।", "Thank you! We have your details.")}</h2>
        <p>{w("আমাদের একজন প্রতিনিধি শীঘ্রই আপনাকে কল করবেন।", "One of us will call you soon.")}</p>
        <button
          type="button"
          onClick={() => {
            setF({
              ...empty,
              course_id: courses.length === 1 ? courses[0].id : "",
            });
            setDone(false);
          }}
        >
          {w("আরেকজনের তথ্য দিন", "Add another person")}
        </button>
      </section>
    );
  }

  return (
    <form onSubmit={send} style={{ display: "grid", gap: 12 }}>
      {error && (
        <p role="alert" style={{ color: "#b42318" }}>
          {error}
        </p>
      )}
      <label>
        {w("আপনার নাম *", "Your name *")}
        <input
          style={box}
          value={f.name}
          maxLength={80}
          onChange={(e) => set("name")(e.target.value)}
          autoComplete="name"
        />
      </label>
      <label>
        {w("মোবাইল নম্বর *", "Mobile number *")}
        <input
          style={box}
          value={f.phone}
          inputMode="tel"
          maxLength={16}
          placeholder="01XXXXXXXXX"
          onChange={(e) => set("phone")(e.target.value)}
          autoComplete="tel"
        />
      </label>
      {asked.includes("course") && courses.length > 0 && (
        <label>
          {w("কোন কোর্সে আগ্রহী *", "Course you are interested in *")}
          <select
            style={box}
            value={f.course_id}
            onChange={(e) => set("course_id")(e.target.value)}
          >
            <option value="">{w("বেছে নিন", "Choose")}</option>
            {courses.map((c) => (
              <option key={c.id} value={c.id}>
                {nameIn(lang, c)}
              </option>
            ))}
          </select>
        </label>
      )}
      {asked.includes("education") && (
        <label>
          {w("শিক্ষাগত যোগ্যতা", "Education")}
          <select
            style={box}
            value={f.education}
            onChange={(e) => set("education")(e.target.value)}
          >
            <option value="">{w("বেছে নিন", "Choose")}</option>
            {EDUCATION.map((x) => (
              <option key={x} value={x}>
                {choiceName(x, lang)}
              </option>
            ))}
          </select>
        </label>
      )}
      {asked.includes("area") && (
        <label>
          {w("এলাকা", "Area")}
          <input
            style={box}
            value={f.area}
            maxLength={120}
            onChange={(e) => set("area")(e.target.value)}
          />
        </label>
      )}
      <input
        aria-hidden
        tabIndex={-1}
        autoComplete="off"
        value={trap}
        onChange={(e) => setTrap(e.target.value)}
        style={{ position: "absolute", left: -9999, width: 1, height: 1 }}
        name="website"
      />
      <button
        type="submit"
        disabled={busy}
        style={{ padding: 12, fontSize: 16 }}
      >
        {busy ? w("পাঠানো হচ্ছে…", "Sending…") : w("পাঠান", "Send")}
      </button>
    </form>
  );
}
