import { readFileSync } from "node:fs";
import { afterEach, describe, expect, it, vi } from "vitest";
import {
  bdMobile,
  CALL_TIMES,
  choiceName,
  EDUCATION,
  coursesIn,
  customValues,
  errorText,
  fetchFormInfo,
  fieldGroups,
  fieldRule,
  fieldShows,
  missingCustom,
  tabTitle,
  validate,
  type FormFields,
  type FormInfo,
  type PublicField,
} from "./publicForm";

const info: FormInfo = {
  open: true,
  institution: "Green College",
  short_name: "GC",
  inviter: { code: "ABCD-EFGH", name: "Rahim Uddin" },
  courses: [{ id: "c1", name: "B.Ed" }],
};

const fields: FormFields = {
  name: "Karim",
  phone: "01300000301",
  course_id: "c1",
  education: "HSC",
  call_time: "সন্ধ্যা",
  area: "",
  note: "",
};

describe("bdMobile", () => {
  it("cleans what people type", () => {
    expect(bdMobile("+880 1300-000301")).toBe("01300000301");
    expect(bdMobile("8801300000301")).toBe("01300000301");
    expect(bdMobile("০১৩০০০০০৩০১")).toBe("01300000301");
    expect(bdMobile("0120000030")).toBeNull();
  });
});

describe("validate", () => {
  it("needs a name, a mobile and one of the offered courses", () => {
    expect(validate(fields, info)).toBeNull();
    expect(validate({ ...fields, name: " " }, info)).toBe("name");
    expect(validate({ ...fields, phone: "123" }, info)).toBe("phone");
    expect(validate({ ...fields, course_id: "other" }, info)).toBe("course");
    expect(
      validate({ ...fields, course_id: "" }, { ...info, courses: [] }),
    ).toBeNull();
  });
});

describe("texts", () => {
  it("names the inviter in the tab title", () => {
    expect(tabTitle(info)).toBe("Rahim Uddin আপনাকে আমন্ত্রণ জানিয়েছেন · GC");
    expect(tabTitle({ ...info, inviter: { code: "x", name: null } })).toBe(
      "ভর্তির আবেদন · GC",
    );
  });
  it("falls back to a general error", () => {
    expect(errorText("busy")).toContain("কয়েক মিনিট");
    expect(errorText("whatever")).toBe(errorText("invalid"));
  });
});

describe("fetchFormInfo", () => {
  afterEach(() => vi.unstubAllEnvs());

  it("refuses malformed codes without asking the server", async () => {
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_URL", "https://db.example.org");
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_ANON_KEY", "anon");
    const fetcher = vi.fn();
    expect(
      await fetchFormInfo("green", "public_refer", "bad code!", fetcher),
    ).toEqual({ open: false });
    expect(fetcher).not.toHaveBeenCalled();
  });

  it("posts the slug, form and code, uncached", async () => {
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_URL", "https://db.example.org");
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_ANON_KEY", "anon");
    const fetcher = vi.fn(
      async () => new Response(JSON.stringify(info), { status: 200 }),
    );
    expect(
      await fetchFormInfo(
        "green",
        "public_refer",
        "ABCD-EFGH",
        fetcher as unknown as typeof fetch,
      ),
    ).toEqual(info);
    const [url, init] = fetcher.mock.calls[0] as unknown as [
      string,
      RequestInit,
    ];
    expect(url).toBe("https://db.example.org/rest/v1/rpc/public_form_info");
    expect(JSON.parse(init.body as string)).toEqual({
      p_slug: "green",
      p_form_key: "public_refer",
      p_ref: "ABCD-EFGH",
    });
    expect(init.cache).toBe("no-store");
  });
});

describe("form layout (D230)", () => {
  const laid: FormInfo = {
    ...info,
    layout: {
      sections: [
        {
          fields: [
            { key: "course", required: false },
            { key: "area", required: true },
            { key: "note", hidden: true },
          ],
        },
      ],
    },
  };

  it("reads the rule of a built-in field", () => {
    expect(fieldRule(info, "course")).toBe("required");
    expect(fieldRule(info, "area")).toBe("show");
    expect(fieldRule(laid, "course")).toBe("show");
    expect(fieldRule(laid, "note")).toBe("hidden");
  });

  it("checks required built-ins and an optional course", () => {
    expect(validate({ ...fields, course_id: "" }, laid)).toBe("required");
    expect(
      validate({ ...fields, course_id: "", area: "Mirpur" }, laid),
    ).toBeNull();
  });

  const custom: PublicField[] = [
    { key: "ssc_gpa", type: "decimal", label_bn: "SSC GPA", required: true },
    { key: "hostel", type: "yes_no", label_bn: "হোস্টেল" },
    { key: "subjects", type: "multi_select", label_bn: "বিষয়" },
  ];

  it("types custom values and finds a missing one", () => {
    expect(missingCustom(custom, {})).toBe("ssc_gpa");
    expect(
      customValues(custom, { ssc_gpa: "৪.৫", hostel: false, subjects: [] }),
    ).toEqual({ ssc_gpa: 4.5, hostel: false });
    expect(customValues(custom, { ssc_gpa: "abc" })).toBeNull();
  });
});

describe("conditions and sections (D255)", () => {
  const cf: PublicField[] = [
    {
      key: "class",
      type: "dropdown",
      label_bn: "শ্রেণি",
      options: [{ key: "c9" }, { key: "c10" }, { key: "c6" }],
    },
    {
      key: "group_name",
      type: "text",
      label_bn: "বিভাগ",
      required: true,
      show_if: { key: "class", values: ["c9", "c10"] },
      section: 2,
      section_bn: "পড়াশোনা",
    },
    {
      key: "hostel",
      type: "yes_no",
      label_bn: "হোস্টেল",
      section: 2,
      section_bn: "পড়াশোনা",
    },
  ];

  it("shows a field only while its condition holds", () => {
    expect(fieldShows(cf[1], { class: "c6" })).toBe(false);
    expect(fieldShows(cf[1], { class: "c10" })).toBe(true);
    expect(fieldShows(cf[1], {})).toBe(false);
    expect(fieldShows(cf[0], {})).toBe(true);
    const two = (match?: string): PublicField => ({
      ...cf[1],
      show_if: { key: "class", values: ["c9"], match, more: [{ key: "hostel", values: ["true"] }] },
    });
    expect(fieldShows(two(), { class: "c9" })).toBe(false);
    expect(fieldShows(two("all"), { class: "c9", hostel: true })).toBe(true);
    expect(fieldShows(two("any"), { class: "c6", hostel: true })).toBe(true);
    expect(fieldShows(two("any"), { class: "c6" })).toBe(false);
  });

  it("does not ask for or send a hidden field", () => {
    expect(missingCustom(cf, { class: "c6" })).toBeNull();
    expect(missingCustom(cf, { class: "c9" })).toBe("group_name");
    expect(customValues(cf, { class: "c6", group_name: "Science" })).toEqual({
      class: "c6",
    });
  });

  it("groups shown fields by section", () => {
    const g = fieldGroups(cf, { class: "c9" });
    expect(g.map(([t, f]) => [t, f.map((x) => x.key)])).toEqual([
      [null, ["class"]],
      ["পড়াশোনা", ["group_name", "hostel"]],
    ]);
  });
});

describe("branches (D290)", () => {
  const two: FormInfo = {
    ...info,
    branches: [
      { id: "m", name: "Mirpur" },
      { id: "u", name: "Uttara" },
    ],
    courses: [
      { id: "c6", name: "Six", branch_id: "m" },
      { id: "c7", name: "Seven" },
      { id: "c8", name: "Eight", branch_id: "u" },
    ],
  };

  it("narrows the classes to a branch and those for every branch", () => {
    expect(coursesIn(two, "m").map((c) => c.id)).toEqual(["c6", "c7"]);
    expect(coursesIn(two, "").map((c) => c.id)).toEqual(["c6", "c7", "c8"]);
    expect(
      coursesIn({ ...two, branches: [two.branches![0]] }, "m"),
    ).toHaveLength(3);
  });

  it("refuses a class of another branch", () => {
    expect(validate({ ...fields, course_id: "c8", branch_id: "m" }, two)).toBe(
      "course",
    );
    expect(
      validate({ ...fields, course_id: "c7", branch_id: "m" }, two),
    ).toBeNull();
  });

  it("asks for a branch the layout requires, only with two branches (D293)", () => {
    const req: FormInfo = {
      ...two,
      layout: { sections: [{ fields: [{ key: "branch", required: true }] }] },
    };
    expect(fieldRule(req, "branch")).toBe("required");
    expect(validate({ ...fields, course_id: "c7" }, req)).toBe("branch");
    expect(
      validate({ ...fields, course_id: "c7", branch_id: "u" }, req),
    ).toBeNull();
    const one = { ...req, branches: [two.branches![0]] };
    expect(validate({ ...fields, course_id: "c7" }, one)).toBeNull();
  });
});

describe("the form in English (D354)", () => {
  it("names every choice, and leaves the value that is sent alone", () => {
    for (const v of [...EDUCATION, ...CALL_TIMES]) {
      expect(choiceName(v, "en")).toMatch(/^[\x20-\x7E]+$/);
      expect(choiceName(v, "bn")).toBe(v);
    }
    expect(errorText("wrong_code", "en")).toBe("The code does not match. Try again.");
    expect(errorText("something new", "en")).toBe("Look at the answers again, then send.");
  });
  it("has an English text beside every Bangla one", () => {
    for (const f of ["src/app/i/[slug]/[[...page]]/AdmissionForm.tsx", "src/app/e/[code]/EventForm.tsx"]) {
      const bare = readFileSync(f, "utf8").split("\n").filter((l) => /[\u0985-\u09B9]/.test(l) && !/w\("|^\s*`|^\s*"[^"]*",$/.test(l));
      expect(bare).toEqual([]);
    }
  });
});
