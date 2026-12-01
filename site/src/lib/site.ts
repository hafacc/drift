import { appName } from "./app.ts";

/** the site's origin, which every head tag's URL must be absolute against */
export const siteUrl = "https://drift.hafa.cc";

/** the link-preview image, drawn by scripts/og-image.html */
export const ogImage = {
  url: `${siteUrl}/og.png`,
  width: 1200,
  height: 630,
  alt: `${appName}: a thermostat dial cooling to 24°`,
};

/** one line on what the apps do, shared by the landing page and its previews */
export const siteDescription =
  "Control your Midea air conditioner on Android, iPhone and Mac, directly over your home Wi-Fi.";

/** a public page's path, title and description, from which its head tags are built */
export interface PageMeta {
  /** where the page lives: "/" or "/privacy", with no trailing slash */
  path: string;
  title: string;
  description: string;
}

/** the absolute URL of a site path */
export function pageUrl(path: string): string {
  return path === "/" ? `${siteUrl}/` : `${siteUrl}${path}`;
}

/** what search engines read about the apps */
export const jsonLd = {
  "@context": "https://schema.org",
  "@type": "SoftwareApplication",
  name: appName,
  url: `${siteUrl}/`,
  description: siteDescription,
  applicationCategory: "UtilitiesApplication",
  operatingSystem: "Android, iOS, macOS",
  offers: { "@type": "Offer", price: "0", priceCurrency: "USD" },
  sameAs: ["https://github.com/hafacc/drift"],
  license: "https://github.com/hafacc/drift/blob/main/LICENSE",
};
