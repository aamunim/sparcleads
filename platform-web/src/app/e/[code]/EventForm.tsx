"use client";

import { useState } from "react";
import { EDUCATION, errorText, rpcHeaders, rpcUrl } from "@/lib/publicForm";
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
    if (bad) return setError(errorText(bad));
    const url = rpcUrl("public_event_register");
    if (!url) return setError(errorText("network"));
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
      if (!out) setError(errorText("network"));
      else if (out.ok !== true) setError(errorText(out.error));
      else setDone(true);
    } catch {
      setError(errorText("network"));
    } finally {
      setBusy(false);
    }
  }

  if (done) {
    return (
      <section>
        <h2>ধন্যবাদ! আপনার তথ্য আমরা পেয়েছি।</h2>
        <p>আমাদের একজন প্রতিনিধি শীঘ্রই আপনাকে কল করবেন।</p>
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
          আরেকজনের তথ্য দিন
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
        আপনার নাম *
        <input
          style={box}
          value={f.name}
          maxLength={80}
          onChange={(e) => set("name")(e.target.value)}
          autoComplete="name"
        />
      </label>
      <label>
        মোবাইল নম্বর *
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
          কোন কোর্সে আগ্রহী *
          <select
            style={box}
            value={f.course_id}
            onChange={(e) => set("course_id")(e.target.value)}
          >
            <option value="">বেছে নিন</option>
            {courses.map((c) => (
              <option key={c.id} value={c.id}>
                {c.name_bn || c.name}
              </option>
            ))}
          </select>
        </label>
      )}
      {asked.includes("education") && (
        <label>
          শিক্ষাগত যোগ্যতা
          <select
            style={box}
            value={f.education}
            onChange={(e) => set("education")(e.target.value)}
          >
            <option value="">বেছে নিন</option>
            {EDUCATION.map((x) => (
              <option key={x} value={x}>
                {x}
              </option>
            ))}
          </select>
        </label>
      )}
      {asked.includes("area") && (
        <label>
          এলাকা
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
        {busy ? "পাঠানো হচ্ছে…" : "পাঠান"}
      </button>
    </form>
  );
}
