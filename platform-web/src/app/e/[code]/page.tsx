import type { Metadata } from "next";
import { eventTitle, fetchEventInfo } from "@/lib/eventForm";
import EventForm from "./EventForm";

type Props = { params: Promise<{ code: string }> };

export async function generateMetadata({ params }: Props): Promise<Metadata> {
  const { code } = await params;
  const info = await fetchEventInfo(code);
  return {
    title: info?.open ? eventTitle(info) : "নিবন্ধন",
    robots: { index: false, follow: false },
  };
}

// The QR self-registration page at a fair stall (spec §6.5).
export default async function EventPage({ params }: Props) {
  const { code } = await params;
  const info = await fetchEventInfo(code);
  if (info === null) {
    return (
      <main lang="bn">
        <h1>সংযোগ করা যায়নি</h1>
        <p>ইন্টারনেট দেখে আবার চেষ্টা করুন।</p>
      </main>
    );
  }
  if (!info.open) {
    return (
      <main lang="bn">
        <h1>এই নিবন্ধন এখন বন্ধ আছে।</h1>
        <p>স্টলে থাকা প্রতিনিধিকে আপনার নাম ও নম্বর দিন।</p>
        <p lang="en">
          Registration is closed. Please give your details to the staff at the
          stall.
        </p>
      </main>
    );
  }
  return (
    <main lang="bn" style={{ maxWidth: 480 }}>
      <header
        style={{
          background: "#1f6f4a",
          color: "#fff",
          padding: "12px 16px",
          margin: "-8px -8px 12px",
        }}
      >
        <strong>{info.short_name || info.institution}</strong>
      </header>
      <h1 style={{ fontSize: 22 }}>{info.event}</h1>
      <EventForm code={code.trim().toUpperCase()} info={info} />
    </main>
  );
}
