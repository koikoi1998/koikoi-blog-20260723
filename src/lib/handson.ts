import { getCollection, type CollectionEntry } from "astro:content";
import { series, type SeriesId } from "./series";

export type Entry = CollectionEntry<"handson">;

export type Lab = {
  id: string;
  handson: Entry;
  notes: Entry[];
  summary?: Entry;
};

export const statusLabel = { todo: "未着手", doing: "実施中", done: "完了" } as const;

export const envLabel = {
  codespaces: "Codespaces",
  docker: "Docker",
  proxmox: "Proxmox",
  aws: "AWS",
} as const;

/** エントリIDの先頭(= フォルダ名)がハンズオンID。index.md のIDはフォルダ名そのものになる。 */
export const labIdOf = (entry: Entry) => entry.id.split("/")[0];

export const urlOf = (entry: Entry) => `/handson/${entry.id}`;

/** ハンズオン単位にまとめ、新しい順に並べる。 */
export async function getLabs(): Promise<Lab[]> {
  const entries = await getCollection("handson", ({ data }) => !data.draft);
  const labs = new Map<string, Lab>();

  for (const e of entries.filter((e) => e.data.kind === "handson")) {
    labs.set(labIdOf(e), { id: labIdOf(e), handson: e, notes: [] });
  }
  for (const e of entries) {
    const lab = labs.get(labIdOf(e));
    if (!lab) continue;
    if (e.data.kind === "note") lab.notes.push(e);
    if (e.data.kind === "summary") lab.summary = e;
  }
  for (const lab of labs.values()) {
    lab.notes.sort((a, b) => (a.data.order ?? 0) - (b.data.order ?? 0));
  }

  return [...labs.values()].sort((a, b) => b.handson.data.pubDate.getTime() - a.handson.data.pubDate.getTime());
}

/** ハンズオン → 補足解説 → まとめ の読む順。 */
export const readingOrder = (lab: Lab): Entry[] => [lab.handson, ...lab.notes, ...(lab.summary ? [lab.summary] : [])];

export const formatDate = (date: Date) =>
  date.toLocaleDateString("ja-JP", { year: "numeric", month: "2-digit", day: "2-digit" }).replaceAll("/", ".");

export type SeriesGroup = {
  id: SeriesId | "other";
  title: string;
  description: string;
  labs: Lab[];
};

/** シリーズごとにまとめる。シリーズの中は公開日の古い順（＝読む順）、同じ日はフォルダ名の順。シリーズの無いものは「その他」。 */
export function groupBySeries(labs: Lab[]): SeriesGroup[] {
  const oldestFirst = [...labs].sort(
    (a, b) => a.handson.data.pubDate.getTime() - b.handson.data.pubDate.getTime() || a.id.localeCompare(b.id),
  );
  const groups: SeriesGroup[] = (Object.keys(series) as SeriesId[]).map((id) => ({
    id,
    ...series[id],
    labs: oldestFirst.filter((lab) => lab.handson.data.series === id),
  }));
  const other = oldestFirst.filter((lab) => !lab.handson.data.series);
  if (other.length > 0) groups.push({ id: "other", title: "その他", description: "", labs: other });
  return groups.filter((g) => g.labs.length > 0);
}

/** そのハンズオンが入っているシリーズと、シリーズの中での位置（1から）。 */
export function seriesOf(lab: Lab, labs: Lab[]) {
  const group = groupBySeries(labs).find((g) => g.id !== "other" && g.labs.some((l) => l.id === lab.id));
  if (!group) return undefined;
  return { group, number: group.labs.findIndex((l) => l.id === lab.id) + 1 };
}
