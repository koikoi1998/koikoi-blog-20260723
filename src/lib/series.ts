/**
 * シリーズ（ハンズオンのまとまり）の定義。ここに書く順がシリーズページでの並び順。
 * ハンズオン記事（index.md）の frontmatter に `series: <キー>` を書くと、そのシリーズに入る。
 * シリーズの中の順番は公開日（pubDate）の古い順で決まるので、番号は管理しない。
 */
export const series = {
  network: {
    title: "ネットワークの基礎",
    description: "Linux と Cisco IOS（CML）で、ルーティング・VLAN・STP などを作り、壊し、直す。CCNA の範囲が目安。",
  },
  hinemos: {
    title: "Hinemos で運用管理を学ぶ",
    description: "監視・ログ・ジョブを1つにまとめる運用管理ソフト Hinemos を、構築から移行の段取りまで一通り体験する。",
  },
} as const;

export type SeriesId = keyof typeof series;
export const seriesIds = Object.keys(series) as [SeriesId, ...SeriesId[]];
