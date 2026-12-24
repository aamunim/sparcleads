// Voice notes and files on the lead panel (D374).

export type VoiceLine = { s: number; e: number; t: string };
export type Voice = {
  id: string; path: string; context: string; duration_sec: number; at: string; by: string | null;
  transcript: 'off' | 'pending' | 'done' | 'failed' | 'limit' | null; segments: VoiceLine[];
};
export type LeadFile = {
  id: string; name: string; mime: string; size_bytes: number; paper: string | null; paper_bn: string | null; at: string; by: string | null;
  state: 'waiting' | 'failed' | 'elsewhere' | 'saved';
};
export type LeadFiles = { on: boolean; drive?: string; files?: LeadFile[] };

const ID = '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}';

/** <institution>/<lead>/<note>.m4a: the only addresses of voice notes. */
export const isVoicePath = (v: string): boolean => new RegExp(`^${ID}/${ID}/${ID}\\.m4a$`, 'i').test(v);
export const isFileId = (v: string): boolean => new RegExp(`^${ID}$`, 'i').test(v);

/** What a browser may show on our own address. Anything else (SVG, HTML) could run as our page, so it is only downloaded. */
export const canShow = (mime: string): boolean => /^(image\/(jpeg|png|webp|gif|heic|heif|bmp)|application\/pdf|audio\/[\w.+-]+)$/i.test(mime.split(';')[0].trim());

export const clock = (sec: number): string => `${Math.floor(sec / 60)}:${String(Math.floor(sec % 60)).padStart(2, '0')}`;

export const sizeText = (bytes: number): string => (bytes >= 1048576 ? `${(bytes / 1048576).toFixed(1)} MB` : `${Math.max(1, Math.round(bytes / 1024))} KB`);

/** The line being said at this moment; -1 before the first. */
export const lineAt = (lines: VoiceLine[], sec: number): number => lines.findLastIndex((x) => x.s <= sec);

export const VOICE_FROM: Record<string, string> = { call: 'Call', whatsapp: 'WhatsApp', visit: 'Campus visit', stage: 'Stage change', lost: 'Not now', reopen: 'Reopened',
  follow_up: 'Next call', fee: 'Fee', payment: 'Payment', discount: 'Discount', refund: 'Refund', admission: 'Admission', cancel: 'Admission cancelled', papers: 'Papers', handover: 'Hand over',
};
export const FILE_STATE: Record<string, string> = { waiting: 'On its way to Drive', failed: 'Could not reach Drive', elsewhere: 'In an earlier Google account' };
