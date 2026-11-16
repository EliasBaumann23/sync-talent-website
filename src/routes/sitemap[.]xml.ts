import { createFileRoute } from "@tanstack/react-router";
import { publishedPublications } from "@/lib/publications";
import { selectedEngagements } from "@/lib/engagements";
import type {} from "@tanstack/react-start";
import { SITE_URL } from "@/lib/seo";

const BASE_URL = SITE_URL;

interface SitemapEntry {
  path: string;
  changefreq?: "weekly" | "monthly" | "daily";
  priority?: string;
}

export const Route = createFileRoute("/sitemap.xml")({
  server: {
    handlers: {
      GET: async () => {
        const entries: SitemapEntry[] = [
          { path: "/", changefreq: "weekly", priority: "1.0" },
          { path: "/services", changefreq: "monthly", priority: "0.9" },
          { path: "/industries", changefreq: "monthly", priority: "0.9" },
          { path: "/knowledge-hub", changefreq: "weekly", priority: "0.9" },
          { path: "/atlas-method", changefreq: "monthly", priority: "0.8" },
          { path: "/discovery-experience", changefreq: "monthly", priority: "0.8" },
          { path: "/atlas-library/search-blueprint", changefreq: "monthly", priority: "0.7" },
          { path: "/atlas-library/talent-lens", changefreq: "monthly", priority: "0.7" },
          { path: "/atlas-library/hiring-confidence-index", changefreq: "monthly", priority: "0.7" },
          { path: "/atlas-library/atlas-notes", changefreq: "weekly", priority: "0.8" },
          { path: "/careers", changefreq: "daily", priority: "0.8" },
          { path: "/about", changefreq: "monthly", priority: "0.6" },
          { path: "/contact", changefreq: "monthly", priority: "0.6" },
          ...selectedEngagements.map((e) => ({
            path: `/selected-engagements/${e.slug}`,
            changefreq: "monthly" as const,
            priority: "0.7",
          })),
          ...publishedPublications.map((p) => ({
            path: `/knowledge-hub/${p.slug}`,
            changefreq: "monthly" as const,
            priority: "0.7",
          })),
        ];

        const urls = entries.map((e) =>
          [
            `  <url>`,
            `    <loc>${BASE_URL}${e.path === "/" ? "/" : e.path}</loc>`,
            e.changefreq ? `    <changefreq>${e.changefreq}</changefreq>` : null,
            e.priority ? `    <priority>${e.priority}</priority>` : null,
            `  </url>`,
          ]
            .filter(Boolean)
            .join("\n"),
        );

        const xml = [
          `<?xml version="1.0" encoding="UTF-8"?>`,
          `<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">`,
          ...urls,
          `</urlset>`,
        ].join("\n");

        return new Response(xml, {
          headers: { "Content-Type": "application/xml", "Cache-Control": "public, max-age=3600" },
        });
      },
    },
  },
});
